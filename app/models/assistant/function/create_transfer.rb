class Assistant::Function::CreateTransfer < Assistant::Function
  include LedgerSupport

  class << self
    def name = "create_transfer"

    def description
      <<~INSTRUCTIONS
        Records money that moved between two of the user's own accounts. It writes
        both sides, so it is never income or spending.

        If one side is already a transaction, use match_transfer. To pay a credit
        card, use pay_card.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[from_account_id to_account_id amount date],
      properties: {
        from_account_id: { type: "string", description: "Account the money leaves" },
        to_account_id: { type: "string", description: "Account the money enters" },
        amount: { type: "number", description: "Positive amount, in the currency of the account it leaves" },
        date: { type: "string", description: "YYYY-MM-DD" },
        exchange_rate: { type: "number", description: "Optional: units of the second currency for one unit of the first. Defaults to the rate of the date" },
        idempotency_key: { type: "string", description: "Optional unique text. A repeat call with it does not record the transfer twice" }
      }
    )
  end

  private
    def perform(params)
      from = writable_account(params["from_account_id"], key: "from_account_id")
      to = writable_account(params["to_account_id"], key: "to_account_id")
      raise InvalidInput.new("same_account", "Choose two different accounts.") if from == to

      transfer = Transfer::Creator.new(
        family: family, source_account_id: from.id, destination_account_id: to.id,
        date: date_param(params, "date"), amount: amount_param(params, "amount"),
        exchange_rate: (amount_param(params, "exchange_rate") if params["exchange_rate"]),
        idempotency_key: params["idempotency_key"].presence
      ).create
      raise ActiveRecord::RecordInvalid, transfer unless transfer.persisted?

      outflow, inflow = [ transfer.outflow_transaction, transfer.inflow_transaction ].map(&:entry)
      {
        success: true,
        transfer: { id: transfer.id, date: outflow.date, sent: money(outflow.amount, outflow.currency), received: money(inflow.amount.abs, inflow.currency), from: from.name, to: to.name },
        message: "Recorded the transfer from #{from.name} to #{to.name}."
      }
    rescue Transfer::Creator::StaleIdempotencyKeyError
      error("idempotency_conflict", "This idempotency_key belongs to a different transfer.")
    end
end
