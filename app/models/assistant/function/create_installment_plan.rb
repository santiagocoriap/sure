class Assistant::Function::CreateInstallmentPlan < Assistant::Function
  include LedgerSupport

  MAX_INSTALLMENTS = 120

  class << self
    def name = "create_installment_plan"

    def description
      <<~INSTRUCTIONS
        Records a credit card purchase paid in installments. It adds one charge for
        each installment, on the due date of its statement. Do not also record
        the purchase with create_transaction.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[account_id name total_amount installments],
      properties: {
        account_id: { type: "string", description: "Credit card account ID from get_accounts" },
        name: { type: "string", description: "What was bought" },
        total_amount: { type: "number", description: "Full price in the card's currency, interest included" },
        installments: { type: "integer", description: "Number of installments, 2 to #{MAX_INSTALLMENTS}" },
        purchased_on: { type: "string", description: "YYYY-MM-DD. Defaults to today" },
        first_payment_on: { type: "string", description: "Due date of the first installment. Defaults to the due date of the statement that covers the purchase" },
        category_id: { type: "string", description: "Category ID from get_categories" }
      }
    )
  end

  private
    def perform(params)
      account = writable_card(params["account_id"])
      count = params["installments"].to_i
      raise InvalidInput.new("invalid_installments", "installments must be from 2 to #{MAX_INSTALLMENTS}.") unless count.between?(2, MAX_INSTALLMENTS)

      purchased_on = date_param(params, "purchased_on", default: Date.current)
      plan = CreditCardInstallmentPlan.transaction do
        account.credit_card_installment_plans.create!(
          family: family, name: params["name"], total_amount: amount_param(params, "total_amount"), currency: account.currency,
          installments_count: count, paid_installments: 0, purchased_on: purchased_on, status: "active",
          first_payment_on: params["first_payment_on"].present? ? date_param(params, "first_payment_on") : account.credit_card.installment_first_payment_on(purchased_on),
          category_id: family_category(params["category_id"])&.id
        ).tap(&:post_remaining_installments!)
      end

      {
        success: true,
        plan: { id: plan.id, name: plan.name, total: money(plan.total_amount, plan.currency), monthly: money(plan.monthly_amount, plan.currency), installments: count, first_payment_on: plan.first_payment_on },
        message: "Added #{plan.name} in #{count} installments to #{account.name}."
      }
    end
end
