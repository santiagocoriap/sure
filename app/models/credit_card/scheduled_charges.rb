# Charges a card has on record but has yet to bill, such as the installments
# left on a purchase. Account balances leave future-dated entries out, so any
# figure for the whole card debt adds these.
class CreditCard::ScheduledCharges
  Charge = Data.define(:account_id, :date, :recorded_on, :amount)

  # @param currency [String, nil] convert every amount to it. Without it each
  #   amount is in its own account's currency.
  def initialize(accounts, currency: nil)
    @accounts = accounts
    @currency = currency
  end

  # @return [Hash{String => BigDecimal}] account id to what is still to be billed
  def totals(as_of: Date.current)
    known_on(as_of).group_by(&:account_id).transform_values { |charges| charges.sum(&:amount) }
  end

  # What was still to be billed on a past day, counting only what was on record then.
  def total_on(date)
    known_on(date).sum(BigDecimal("0"), &:amount)
  end

  # Debt still to be billed counts from the day it was recorded, so it comes
  # off a net worth line. A debt line shows debt as a positive amount.
  def subtract_from(series, debt_line: false)
    return series if charges.empty?

    previous = nil
    values = series.values.map do |point|
      scheduled = debt_line ? -total_on(point.date) : total_on(point.date)
      money = Money.new(point.value.amount - scheduled, currency)
      trend = Trend.new(current: money, previous: previous || money, favorable_direction: series.favorable_direction)
      previous = money
      Series::Value.new(date: point.date, date_formatted: point.date_formatted, value: money, trend: trend)
    end

    Series.new(start_date: series.start_date, end_date: series.end_date, interval: series.interval,
               values: values, favorable_direction: series.favorable_direction)
  end

  private
    attr_reader :accounts, :currency

    def known_on(date)
      charges.select { |charge| charge.date > date && charge.recorded_on <= date }
    end

    def charges
      @charges ||= accounts.empty? ? [] : entries.filter_map { |entry| build(entry) }
    end

    # A charge billed on the day it was recorded, or before, was never scheduled.
    def entries
      Entry.where(account_id: accounts.map(&:id), entryable_type: "Transaction")
           .excluding_pending
           .excluding_split_parents
           .where("entries.date > entries.created_at::date")
           .includes(:entryable)
    end

    def build(entry)
      target = currency || account_currencies[entry.account_id]
      # The latest rate stands for a day that has none yet.
      money = entry.amount_money.exchange_to(target, date: [ entry.date, Date.current ].min, custom_rate: custom_rate(entry, target))
      Charge.new(account_id: entry.account_id, date: entry.date, recorded_on: entry.created_at.to_date, amount: money.amount)
    rescue Money::ConversionError
      nil
    end

    # The rate stored on a transaction converts to the account's currency only.
    def custom_rate(entry, target)
      entry.entryable.exchange_rate if target == account_currencies[entry.account_id]
    end

    def account_currencies
      @account_currencies ||= accounts.to_h { |account| [ account.id, account.currency ] }
    end
end
