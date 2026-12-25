# What a trip costs, from the transactions that carry its tag. Amounts are in
# the trip's currency, at the exchange rate of each transaction's own date.
class Trip::Report
  Row = Data.define(:entry, :date, :amount, :category) do
    def name = entry.name
  end
  Purchase = Data.define(:entry, :name, :date, :amount, :charges)
  CategoryTotal = Data.define(:category, :amount, :planned, :share)
  Day = Data.define(:date, :amount, :phase)

  # Money that only moves between the user's own accounts.
  INTERNAL_KINDS = %w[funds_movement cc_payment].freeze
  SUGGESTION_LIMIT = 30

  attr_reader :trip

  def initialize(trip, accounts:)
    @trip = trip
    @accounts = accounts
  end

  # Every tagged row with a known exchange rate, newest first. A refund is negative.
  def rows
    @rows ||= tagged_entries.filter_map do |entry|
      amount = convert(entry)
      Row.new(entry: entry, date: entry.date, amount: amount, category: entry.transaction.category) if amount
    end
  end

  def missing_currencies
    rows
    Array(@missing_currencies).uniq.sort
  end

  def spent_rows = rows.select { |row| row.date <= Date.current }
  def spent = sum(spent_rows)

  # Card installments and other charges dated after today.
  def still_to_pay = sum(rows) - spent
  def total = sum(rows)

  def remaining = trip.spending_limit && trip.spending_limit - total
  def used_percent = trip.spending_limit&.positive? ? (total / trip.spending_limit * 100).round : nil
  def over_budget? = remaining&.negative? || false

  # Flights and hotels paid in advance are part of what a day of the trip cost.
  def cost_per_day = total / trip.days

  # Spent on the days of the trip itself, for each day so far.
  def on_trip_per_day
    days = [ [ Date.current, trip.ends_on ].min - trip.starts_on + 1, 0 ].max.to_i
    days.zero? ? nil : sum(rows.select { |row| phase_of(row.date) == :during }) / days
  end

  # What is left for each day that remains, today included.
  def left_per_day
    return if remaining.nil? || trip.status == :past

    days = (trip.ends_on - [ Date.current, trip.starts_on ].max).to_i + 1
    [ remaining, 0 ].max / days
  end

  def by_phase
    totals = rows.group_by { |row| phase_of(row.date) }.transform_values { |group| sum(group) }
    %i[before during after].index_with { |phase| totals.fetch(phase, BigDecimal("0")) }
  end

  def by_category
    spent_by = rows.group_by(&:category).transform_values { |group| sum(group) }
    planned_by = trip.items.group_by(&:category).transform_values { |items| items.sum(&:amount) }
    categories = (spent_by.keys + planned_by.keys.compact).uniq
    whole = spent_by.values.select(&:positive?).sum

    categories.map do |category|
      amount = spent_by.fetch(category, BigDecimal("0"))
      CategoryTotal.new(
        category: category,
        amount: amount,
        planned: category && planned_by[category],
        share: whole.positive? ? (amount / whole * 100).clamp(0, 100).to_f : 0.0
      )
    end.sort_by { |row| [ -row.amount, row.category&.name.to_s ] }
  end

  # One bar for each day of the trip, days without spending included.
  def daily
    totals = rows.group_by(&:date).transform_values { |group| sum(group) }
    (trip.starts_on..trip.ends_on).map { |date| Day.new(date: date, amount: totals.fetch(date, BigDecimal("0")), phase: phase_of(date)) }
  end

  # The largest purchases. The installments of one purchase count as one.
  def biggest(limit = 5)
    rows.select { |row| row.amount.positive? }.group_by { |row| purchase_key(row.entry) }.map do |_key, charges|
      first = charges.min_by(&:date)
      Purchase.new(entry: first.entry, name: first.name.sub(CreditCard::PaymentAllocation::INSTALLMENT_NAME, "").strip, date: first.date, amount: sum(charges), charges: charges.size)
    end.max_by(limit, &:amount)
  end

  # Expenses on the days of the trip that do not carry its tag yet.
  def suggestions
    return Entry.none if trip.tag_id.nil?

    base_entries
      .where(date: trip.starts_on..trip.ends_on)
      .where("entries.amount > 0")
      .where.not(entryable_id: tagged_ids)
      .where.not(entryable_id: Transaction.where.not(credit_card_installment_plan_id: nil).select(:id))
      .reverse_chronological
      .limit(SUGGESTION_LIMIT)
  end

  private
    def purchase_key(entry)
      plan_id = entry.transaction.credit_card_installment_plan_id
      return plan_id if plan_id

      match = entry.name.match(CreditCard::PaymentAllocation::INSTALLMENT_NAME)
      match ? [ entry.account_id, match.pre_match.strip, match[2] ] : entry.id
    end

    attr_reader :accounts

    def sum(rows) = rows.sum(BigDecimal("0"), &:amount)

    def phase_of(date)
      return :before if date < trip.starts_on

      date > trip.ends_on ? :after : :during
    end

    def tagged_ids
      Tagging.where(tag_id: trip.tag_id, taggable_type: "Transaction").select(:taggable_id)
    end

    def tagged_entries
      return [] if trip.tag_id.nil?

      base_entries.where(entryable_id: tagged_ids).reverse_chronological
    end

    def base_entries
      Entry
        .where(account_id: accounts.select(:id), entryable_type: "Transaction", excluded: false)
        .where(entryable_id: Transaction.where.not(kind: INTERNAL_KINDS).select(:id))
        .excluding_split_parents
        .includes(:account, entryable: [ :category, :merchant ])
    end

    def convert(entry)
      @missing_currencies ||= []
      return entry.amount if entry.currency == trip.currency

      # A charge in the future has no rate yet: the latest one is the estimate.
      rates = (@rates ||= Hash.new { |cache, key| cache[key] = ExchangeRate.find_stored_rate(from: key[0], to: trip.currency, date: key[1]) })
      rate = rates[[ entry.currency, [ entry.date, Date.current ].min ]]
      return (entry.amount * (rate.respond_to?(:rate) ? rate.rate : rate)).round(4) if rate

      @missing_currencies << entry.currency
      nil
    end
end
