class Assistant::Function::UpdateAccount < Assistant::Function
  include LedgerSupport

  class << self
    def name = "update_account"

    def description
      <<~INSTRUCTIONS
        Changes an account: its name, notes, today's balance, a credit card's limit
        and usual days, or whether it is active. Only the fields you pass change.

        Setting `balance` records a correction. If transactions are missing, add them
        with create_transaction instead. A bank-linked account gets its balance from
        the bank, so its balance cannot be set here.
        An inactive account keeps its history but leaves the totals. Accounts cannot
        be deleted with this tool.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[account_id],
      properties: {
        account_id: { type: "string", description: "Account ID from get_accounts" },
        name: { type: "string", description: "New name" },
        notes: { type: "string", description: "New notes" },
        balance: { type: "number", description: "Balance today. Money owed is a positive number" },
        active: { type: "boolean", description: "false hides the account from totals, true brings it back" },
        credit_limit: { type: "number", description: "Credit cards only" },
        closing_day: { type: "integer", description: "Credit cards only: usual closing day, 1 to 31" },
        due_day: { type: "integer", description: "Credit cards only: usual due day, 1 to 31" }
      }
    )
  end

  private
    CARD_FIELDS = { "credit_limit" => :credit_limit, "closing_day" => :statement_close_day, "due_day" => :due_day }.freeze

    def perform(params)
      account = writable_account(params["account_id"])
      card_changes = CARD_FIELDS.select { |key, _| params.key?(key) }.to_h { |key, column| [ column, params[key] ] }
      raise InvalidInput.new("not_a_credit_card", "#{account.name} is not a credit card.") if card_changes.any? && !account.credit_card?
      raise InvalidInput.new("linked_account", "The bank sets the balance of #{account.name}.") if params.key?("balance") && account.linked?

      Account.transaction do
        account.update!(params.slice("name", "notes")) if params.slice("name", "notes").any?
        account.credit_card.update!(card_changes) if card_changes.any?
        change_balance(account, amount_param(params, "balance", positive: false)) if params.key?("balance")
        change_status(account, params["active"]) if params.key?("active")
        account.lock_saved_attributes!
      end
      account.sync_later

      { success: true, account: account_result(account.reload), message: "Saved #{account.name}." }
    end

    def change_balance(account, balance)
      result = account.set_current_balance(balance, schedule_sync: false)
      raise InvalidInput.new("balance_not_saved", result.error.to_s) unless result.success?
    end

    def change_status(account, active)
      account.enable! if active && account.may_enable?
      account.disable! if !active && account.may_disable?
    end
end
