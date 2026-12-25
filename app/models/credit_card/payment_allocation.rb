# Works out which charges on a card are paid. A payment settles the oldest
# charges first, so whatever is still owed is always the newest charges. This
# reads the debt itself and needs no link between a payment and a purchase:
# record one payment and every charge it covers turns paid.
class CreditCard::PaymentAllocation
  Line = Data.define(:entry, :amount, :unpaid) do
    def paid? = unpaid.zero?
    def partly_paid? = !paid? && unpaid < amount
    def installment? = entry.transaction.installment_number.present? || entry.name.match?(CreditCard::PaymentAllocation::INSTALLMENT_NAME)
  end

  StatementGroup = Data.define(:due_on, :closing_on, :lines) do
    def total = lines.sum(&:amount)
    def unpaid = lines.sum(&:unpaid)
    def paid? = lines.all?(&:paid?)
    def paid_amount = total - unpaid
  end

  # "Bike (3/6)"
  INSTALLMENT_NAME = %r{\((\d+)/(\d+)\)\s*\z}

  # Banks round, so a remainder this small is not a debt.
  ROUNDING = BigDecimal("0.05")

  attr_reader :account

  def initialize(account)
    @account = account
  end

  # Every charge, oldest first, with what is still owed on it.
  def lines
    @lines ||= begin
      left = total_debt
      charges.reverse.map do |entry, amount|
        unpaid = directly_paid_ids.include?(entry.entryable_id) ? BigDecimal("0") : [ left, amount ].min
        left -= unpaid
        unpaid = BigDecimal("0") if unpaid <= ROUNDING
        Line.new(entry: entry, amount: amount, unpaid: unpaid)
      end.reverse
    end
  end

  def paid_transaction_ids
    lines.select(&:paid?).map { |line| line.entry.entryable_id }.to_set
  end

  # The whole debt: billed and still to be billed.
  def total_debt
    [ account.balance + charges.sum(BigDecimal("0")) { |entry, amount| entry.date > Date.current ? amount : 0 } + scheduled_credits, 0 ].max
  end

  # What is still owed on the statements due by the end of this month.
  def due_by(date)
    unpaid_statements.select { |statement| statement.due_on && statement.due_on <= date }
  end

  # Charges grouped by the statement they are paid in, by due date.
  def statements
    @statements ||= lines.group_by { |line| statement_for(line) }.map do |statement, grouped|
      StatementGroup.new(due_on: statement&.due_on, closing_on: statement&.closing_on, lines: grouped)
    end.sort_by { |group| group.due_on || Date.current }
  end

  def unpaid_statements = statements.reject(&:paid?)
  def paid_statements = statements.select(&:paid?).reverse

  # Brings each plan's paid count in line with what the payments cover.
  def apply!
    paid_ids = paid_transaction_ids
    account.credit_card_installment_plans.where.not(status: "cancelled").find_each { |plan| plan.update_paid_installments!(paid_ids) }
  end

  private
    def transactions
      @transactions ||= account.entries
        .where(entryable_type: "Transaction")
        .excluding_pending
        .excluding_split_parents
        .includes(entryable: [ :category, :credit_card_installment_plan ])
        .order(:date, :created_at, :id)
        .filter_map { |entry| [ entry, converted_amount(entry) ] }
    end

    def charges
      @charges ||= transactions.select { |_entry, amount| amount&.positive? }
    end

    def scheduled_credits
      transactions.sum(BigDecimal("0")) { |entry, amount| entry.date > Date.current && amount&.negative? ? amount : 0 }
    end

    # A payment recorded for one plan ("mark next paid") settles that plan's
    # own earliest charges, whatever else is open on the card.
    def directly_paid_ids
      @directly_paid_ids ||= begin
        payments = transactions.select { |entry, amount| amount&.negative? && entry.transaction.credit_card_installment_plan_id }
                               .group_by { |entry, _amount| entry.transaction.credit_card_installment_plan_id }
        charges.group_by { |entry, _amount| entry.transaction.credit_card_installment_plan_id }.flat_map do |plan_id, plan_charges|
          covered = -(payments[plan_id] || []).sum(BigDecimal("0")) { |_entry, amount| amount }
          next [] if plan_id.nil?

          plan_charges.take_while { |_entry, amount| (covered -= amount) >= -ROUNDING }.map { |entry, _amount| entry.entryable_id }
        end.to_set
      end
    end


    def statement_for(line)
      schedule = @schedule ||= account.credit_card.statement_schedule
      date = line.entry.date
      # Installments are posted on their due date, other charges on the day of purchase.
      line.installment? ? schedule.nearest_due(date) : schedule.due_between(date, date).first || schedule.covering(date)
    end

    # nil for a currency with no rate, which the account balance leaves out too.
    def converted_amount(entry)
      entry.amount_money.exchange_to(
        account.currency,
        date: [ entry.date, Date.current ].min,
        custom_rate: entry.transaction.exchange_rate
      ).amount
    rescue Money::ConversionError
      nil
    end
end
