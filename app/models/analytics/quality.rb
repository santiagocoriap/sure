# The last view: open problems that make the other views less exact.
class Analytics::Quality
  Check = Data.define(:key, :count, :weight) do
    def ok? = count.zero?
  end

  def initialize(data, user:)
    @data = data
    @user = user
  end

  def checks
    @checks ||= [
      Check.new(key: :uncategorized, count: uncategorized.size, weight: 1),
      Check.new(key: :unconfirmed_transfers, count: unconfirmed_transfers, weight: 2),
      Check.new(key: :possible_duplicates, count: possible_duplicates.sum { |rows| rows.size - 1 }, weight: 1),
      Check.new(key: :missing_rates, count: data.missing_currencies.size, weight: 5),
      Check.new(key: :cards_without_dates, count: cards_without_dates.size, weight: 5)
    ]
  end

  # 100 less the share of the period's transactions with an open problem.
  def score
    return if data.current.empty?

    problems = checks.sum { |check| check.count * check.weight }
    (100 - (problems * 100.0 / [ data.current.size, 1 ].max)).clamp(0, 100).round
  end

  # Same account, date, amount and name.
  def possible_duplicates
    @possible_duplicates ||= data.current
      .group_by { |row| [ row.account_id, row.date, row.amount, row.kind, row.name.to_s.downcase ] }
      .values.select { |rows| rows.size > 1 }
  end

  def cards_without_dates
    @cards_without_dates ||= user.finance_accounts.visible.where(accountable_type: "CreditCard").includes(:accountable)
      .select { |account| account.credit_card.due_day.blank? && account.credit_card_billing_cycles.none? }
  end

  private
    attr_reader :data, :user

    def uncategorized = data.current.select { |row| row.category_id.nil? && row.kind != "investment" }

    def unconfirmed_transfers
      Transfer.where(status: "pending")
        .joins(outflow_transaction: :entry)
        .where(entries: { account_id: user.finance_accounts.select(:id), date: data.filters.range })
        .count
    end
end
