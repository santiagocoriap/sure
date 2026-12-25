class Assistant::Function::PayCard < Assistant::Function
  include LedgerSupport

  class << self
    def name = "pay_card"

    def description
      <<~INSTRUCTIONS
        Records in Sure a credit card payment that the user already made. It moves no
        real money. The payment settles the oldest charges first, and the purchases
        and installments it covers turn paid.

        Leave out `amount` to pay everything on the next unpaid statement.
        `from_account_id` is the account the money left. Without it, only the card's
        debt goes down, which is right only when no account of the user paid.
        If the payment is already in the bank account as a transaction, use
        match_transfer instead, or it counts twice.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[account_id],
      properties: {
        account_id: { type: "string", description: "Credit card account ID from get_accounts" },
        amount: { type: "number", description: "Positive amount in the card's currency. Defaults to what is owed on the next statement" },
        date: { type: "string", description: "Payment date, YYYY-MM-DD. Defaults to today" },
        from_account_id: { type: "string", description: "Account the money left" },
        idempotency_key: { type: "string", description: "Optional unique text. A repeat call with it does not record the payment twice. Needs from_account_id" }
      }
    )
  end

  private
    def perform(params)
      card = writable_card(params["account_id"])
      before = CreditCard::PaymentAllocation.new(card)
      amount = params["amount"] ? amount_param(params, "amount") : before.unpaid_statements.first&.unpaid
      raise InvalidInput.new("nothing_owed", "Nothing is owed on #{card.name}.") if amount.nil?

      paid_before = before.paid_transaction_ids
      payment = CreditCard::StatementPayment.new(
        account: card, amount: amount, date: date_param(params, "date", default: Date.current),
        source_account: params["from_account_id"].presence && writable_account(params["from_account_id"], key: "from_account_id"),
        idempotency_key: params["idempotency_key"].presence
      )
      raise ActiveRecord::RecordInvalid, payment unless payment.save

      # The card's balance is updated by the sync in the background, so what the
      # payment covers is worked out from the debt before it.
      left = amount
      covered = before.lines.reject(&:paid?).take_while { |line| (left -= line.unpaid) >= -CreditCard::PaymentAllocation::ROUNDING }
        .reject { |line| paid_before.include?(line.entry.entryable_id) }
      {
        success: true,
        payment: { transaction_id: payment.entry.entryable_id, date: payment.date, amount: money(amount, card.currency), from: payment.source_account&.name },
        now_paid: covered.map { |line| { transaction_id: line.entry.entryable_id, name: line.entry.name, amount: money(line.amount, card.currency) } },
        debt_after: money([ before.total_debt - amount, 0 ].max, card.currency),
        message: "Recorded the payment to #{card.name}."
      }
    rescue Transfer::Creator::StaleIdempotencyKeyError
      error("idempotency_conflict", "This idempotency_key belongs to a different payment.")
    end
end
