# The fourth view: card debt by the month it falls due, how the user pays, and
# spending seen in a second currency.
class Analytics::Commitments
  CardMonth = Data.define(:month, :values)
  Card = Data.define(:account, :debt, :limit) do
    def used = limit&.positive? ? (debt / limit * 100).to_f.round : nil
  end

  def initialize(data, user:)
    @data = data
    @user = user
  end

  def cards
    @cards ||= accounts.map do |account|
      Card.new(account: account, debt: convert(allocation(account).total_debt, account), limit: account.credit_card.estimated_credit_limit&.then { |limit| convert(limit, account) })
    end
  end

  def total_debt = cards.sum(0.to_d, &:debt)

  # What is still owed, by the month of its due date. A card without due dates
  # uses the month of each charge. Overdue amounts go to this month.
  def by_month
    @by_month ||= begin
      totals = Hash.new { |months, month| months[month] = Hash.new(0.to_d) }
      accounts.each do |account|
        allocation(account).unpaid_statements.each do |statement|
          statement.lines.each do |line|
            month = [ (statement.due_on || line.entry.date).beginning_of_month, Date.current.beginning_of_month ].max
            totals[month][account.id] += convert(line.unpaid, account)
          end
        end
      end
      last = totals.keys.max
      last ? months_until(last).map { |month| CardMonth.new(month: month, values: totals[month].to_h) } : []
    end
  end

  # The other currency of the user's money, when its rates are stored.
  def second_currency = (data.filters.currency_options - [ data.currency ]).first

  # Monthly spending in both currencies, with the first full month as 100. The
  # lines part when the exchange rate moves.
  def currency_index
    return if second_currency.nil?

    other = Analytics::Dataset.new(data.filters, user: user, currency: second_currency)
    months = data.full_months.drop_while { |month| data.spending(data.by_month.fetch(month, [])).zero? }
    return if months.size < 2

    { months: months, series: [ data, other ].to_h { |set| [ set.currency, index(set, months) ] } }
  end

  private
    attr_reader :data, :user

    def accounts
      @accounts ||= user.finance_accounts.visible.where(accountable_type: "CreditCard").includes(:accountable)
        .then { |cards| data.filters.account_ids.any? ? cards.where(id: data.filters.account_ids) : cards }
        .order(:name).to_a
    end

    def allocation(account)
      (@allocations ||= {})[account.id] ||= CreditCard::PaymentAllocation.new(account)
    end

    def convert(amount, account)
      Money.new(amount, account.currency).exchange_to(data.currency).amount
    rescue Money::ConversionError
      BigDecimal("0")
    end

    def months_until(last)
      month = Date.current.beginning_of_month
      months = []
      while month <= last
        months << month
        month = month.next_month
      end
      months
    end

    def index(set, months)
      amounts = months.map { |month| set.spending(set.by_month.fetch(month, [])) }
      amounts.map { |amount| amounts.first.zero? ? nil : (amount / amounts.first * 100).to_f.round(1) }
    end
end
