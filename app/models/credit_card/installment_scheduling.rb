# Fork feature: places installment plans and card payments on the card's cycle,
# with per-month overrides from CreditCardBillingCycle. Kept apart from
# CreditCard so upstream changes to that file merge cleanly.
module CreditCard::InstallmentScheduling
  extend ActiveSupport::Concern

  included do
    # The fork stored the close day in `closing_day` before upstream added
    # `statement_close_day`. The old column stays in the database, unread, so a
    # rollback to an earlier image still works.
    self.ignored_columns += [ "closing_day" ]
    alias_attribute :closing_day, :statement_close_day
  end

  def available_credit_amount
    return available_credit if available_credit.present?
    return nil if credit_limit.blank? || account.blank?

    [ credit_limit - total_debt, 0 ].max
  end

  # The limit, or without one the debt plus the credit still available.
  def estimated_credit_limit
    credit_limit.presence || (total_debt + available_credit if available_credit.present?)
  end

  # Unlike CreditCard#utilization_percent, estimates the limit from the balance
  # and the available credit when no limit is set, and stops at 100 for the bar.
  def estimated_utilization_percent
    return nil if account.blank?

    limit = estimated_credit_limit
    return nil if limit.blank? || limit <= 0

    ((total_debt / limit) * 100).clamp(0, 100)
  end

  # Billed debt plus the installments still to be billed: a purchase in
  # installments takes up its whole price of the limit from the first day.
  def total_debt
    account.balance + (CreditCard::ScheduledCharges.new([ account ]).totals[account.id] || 0)
  end

  # The real due date the user recorded for the statement closing near `close_date`.
  def recorded_due_date_for(close_date)
    account&.credit_card_billing_cycles.to_a
           .select { |cycle| (cycle.closing_on - close_date).abs < CreditCardBillingCycle::MIN_DAYS_APART }
           .min_by { |cycle| (cycle.closing_on - close_date).abs }&.due_on
  end

  # The card's statements, real dates first and usual days for the rest.
  def statement_schedule
    CreditCard::StatementSchedule.new(
      closing_day: closing_day,
      due_day: due_day,
      cycles: account&.credit_card_billing_cycles.to_a
    )
  end

  # Every payment due in the period. A month can hold two, when one statement
  # is due at its start and the next at its end.
  def payment_due_dates_in(period)
    statement_schedule.due_between(*period_bounds(period)).map(&:due_on)
  end

  def payment_due_on_for(period)
    payment_due_dates_in(period).first
  end

  def closing_on_for(period)
    statement_schedule.closing_between(*period_bounds(period)).first&.closing_on
  end

  # First installment payment date for a purchase made on `purchase_date`: the
  # day before the due date of the statement it closes in. Falls back to the
  # first of next month when the card has no statement dates.
  def installment_first_payment_on(purchase_date)
    statement = statement_schedule.covering(purchase_date)
    statement ? statement.due_on - 1 : purchase_date.next_month.beginning_of_month
  end

  private
    def period_bounds(period)
      return [ period.start_date, period.end_date ] if period.respond_to?(:start_date)
      return [ period.first, period.last ] if period.is_a?(Range)

      [ period.beginning_of_month, period.end_of_month ]
    end
end
