class Assistant::Function::CreateAccount < Assistant::Function
  include LedgerSupport

  class << self
    def name = "create_account"

    def description
      <<~INSTRUCTIONS
        Creates a manual account: a bank account, credit card, investment, loan,
        property or any other thing the user owns or owes.

        `balance` is what the account holds today. For a CreditCard, Loan or
        OtherLiability it is what the user owes, as a positive number.
        Check get_accounts first so that you do not create an account twice.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[name type balance],
      properties: {
        name: { type: "string", description: "Account name, unique for this user's accounts" },
        type: { type: "string", enum: Accountable::TYPES, description: "Depository is a bank account, wallet or cash" },
        balance: { type: "number", description: "Balance today. Money owed is a positive number" },
        subtype: { type: "string", description: "Optional, for example checking, savings, credit_card, brokerage or mortgage" },
        currency: { type: "string", description: "ISO 4217 code. Defaults to the family's currency" },
        opening_date: { type: "string", description: "First day of the account's history, YYYY-MM-DD. Defaults to two years ago" },
        institution_name: { type: "string", description: "Bank or company" },
        notes: { type: "string", description: "Free text" },
        credit_limit: { type: "number", description: "Credit cards only" },
        closing_day: { type: "integer", description: "Credit cards only: usual day of the month a statement closes, 1 to 31" },
        due_day: { type: "integer", description: "Credit cards only: usual day of the month a statement is due, 1 to 31" }
      }
    )
  end

  private
    def perform(params)
      name = params["name"].to_s.strip
      raise InvalidInput.new("invalid_name", "name is required.") if name.empty?
      raise InvalidInput.new("invalid_type", "type must be one of #{Accountable::TYPES.join(", ")}.") unless Accountable::TYPES.include?(params["type"])
      raise InvalidInput.new("already_exists", "There is already an account with this name. Use update_account.") if user.accessible_accounts.where("LOWER(name) = ?", name.downcase).exists?

      type = Accountable.from_type(params["type"])
      subtype = params["subtype"].presence
      if subtype && type.const_defined?(:SUBTYPES) && !type::SUBTYPES.key?(subtype)
        raise InvalidInput.new("invalid_subtype", "subtype must be one of #{type::SUBTYPES.keys.join(", ")}.")
      end

      account = Account.transaction do
        family.accounts.create_and_sync(
          {
            name: name, owner: user, balance: amount_param(params, "balance", positive: false), currency: currency_param(params, family.currency),
            accountable_type: params["type"], subtype: subtype, institution_name: params["institution_name"].presence, notes: params["notes"].presence,
            accountable_attributes: card_attributes(params)
          },
          opening_balance_date: date_param(params, "opening_date", default: 2.years.ago.to_date)
        ).tap(&:lock_saved_attributes!)
      end

      { success: true, account: account_result(account), message: "Created the account #{account.name}." }
    end

    def card_attributes(params)
      return {} unless params["type"] == "CreditCard"

      { credit_limit: params["credit_limit"], statement_close_day: params["closing_day"], due_day: params["due_day"] }.compact
    end
end
