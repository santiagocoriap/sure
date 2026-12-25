class Assistant::Function::SetCardStatement < Assistant::Function
  include LedgerSupport

  class << self
    def name = "set_card_statement"

    def description
      <<~INSTRUCTIONS
        Records the real closing and due dates of one credit card statement. Banks
        move these dates every month, and recorded dates win over the card's usual
        days. Two statements can be due in the same month. Unpaid installments move to the new due date.

        To correct a statement, pass a closing date near the recorded one with
        `replaces_closing_on` set to the recorded closing date.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[account_id closing_on due_on],
      properties: {
        account_id: { type: "string", description: "Credit card account ID from get_accounts" },
        closing_on: { type: "string", description: "YYYY-MM-DD" },
        due_on: { type: "string", description: "YYYY-MM-DD, after closing_on" },
        replaces_closing_on: { type: "string", description: "Closing date of the recorded statement to correct" }
      }
    )
  end

  private
    def perform(params)
      account = writable_card(params["account_id"])
      cycles = account.credit_card_billing_cycles
      closing_on = date_param(params, "closing_on")
      cycle = cycles.find_by(closing_on: date_param(params, "replaces_closing_on", default: closing_on))
      raise InvalidInput.new("statement_not_found", "No statement closes on replaces_closing_on.") if cycle.nil? && params["replaces_closing_on"].present?

      cycle ||= cycles.new
      cycle.update!(closing_on: closing_on, due_on: date_param(params, "due_on"))
      account.sync_later

      { success: true, statement: { closing_on: cycle.closing_on, due_on: cycle.due_on }, message: "#{account.name}: closes on #{cycle.closing_on} and is due on #{cycle.due_on}." }
    end
end
