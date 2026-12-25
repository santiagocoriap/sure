class Assistant::Function::GetCardStatements < Assistant::Function
  include LedgerSupport

  PAID_LIMIT = 3

  class << self
    def name = "get_card_statements"

    def description
      <<~INSTRUCTIONS
        A credit card's statements: closing date, due date, charges and installments,
        and what is paid and still owed on each one. Unpaid statements come first by
        due date, future installments included. Then come the last #{PAID_LIMIT} paid ones.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(required: %w[account_id], properties: { account_id: { type: "string", description: "Credit card account ID from get_accounts" } })
  end

  private
    def perform(params)
      account = find_in(user.accessible_accounts, params["account_id"], "account_id", "an account this user can see")
      raise InvalidInput.new("not_a_credit_card", "#{account.name} is not a credit card.") unless account.credit_card?

      allocation = CreditCard::PaymentAllocation.new(account)
      {
        account: { id: account.id, name: account.name, closing_day: account.credit_card.closing_day, due_day: account.credit_card.due_day },
        total_debt: money(allocation.total_debt, account.currency),
        unpaid_statements: allocation.unpaid_statements.map { |statement| statement_result(statement, account.currency) },
        paid_statements: allocation.paid_statements.first(PAID_LIMIT).map { |statement| statement_result(statement, account.currency) },
        recorded_dates: account.credit_card_billing_cycles.ordered.limit(12).map { |cycle| { closing_on: cycle.closing_on, due_on: cycle.due_on } }
      }
    end
end
