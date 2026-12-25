class CreditCardBillingCycle < ApplicationRecord
  belongs_to :account

  validates :closing_on, :due_on, presence: true
  validate :account_is_credit_card
  validate :due_after_closing
  validate :closing_apart_from_others

  scope :ordered, -> { order(closing_on: :desc) }

  # A payment due date moves the installments that fall due on it.
  after_commit :reschedule_installments, on: %i[create update destroy]

  # Two statements can close or fall due in one calendar month, but never this
  # close together: that is the same statement entered twice.
  MIN_DAYS_APART = 15

  private
    def account_is_credit_card
      return if account&.credit_card?

      errors.add(:account, "must be a credit card")
    end

    def due_after_closing
      return if closing_on.blank? || due_on.blank?
      return if due_on > closing_on

      errors.add(:due_on, "must be after the closing date")
    end

    def closing_apart_from_others
      return if closing_on.blank? || account_id.blank?

      near = (closing_on - MIN_DAYS_APART + 1)..(closing_on + MIN_DAYS_APART - 1)
      clashing = CreditCardBillingCycle.where(account_id: account_id, closing_on: near).where.not(id: id)

      errors.add(:closing_on, "is too close to another statement") if clashing.exists?
    end

    def reschedule_installments
      return if account.nil? || account.destroyed? || destroyed_by_association

      account.credit_card_billing_cycles.reset
      account.credit_card_installment_plans.active.each do |plan|
        plan.account = account
        plan.reschedule_unpaid_charges!
      end
    end
end
