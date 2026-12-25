require "test_helper"

class CreditCard::StatementScheduleTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:credit_card)
    @account.credit_card.update!(closing_day: 19, due_day: 5)
  end

  test "a month can hold two due dates" do
    record "2026-02-19", "2026-03-02"
    record "2026-03-18", "2026-03-31"

    assert_equal [ Date.new(2026, 3, 2), Date.new(2026, 3, 31) ],
      card.payment_due_dates_in(Date.new(2026, 3, 1)..Date.new(2026, 3, 31))
  end

  test "installments follow the statements, so both March dates take one" do
    record "2026-02-19", "2026-03-02"
    record "2026-03-18", "2026-03-31"
    plan = @account.credit_card_installment_plans.create!(
      name: "TV", total_amount: 300, installments_count: 3, purchased_on: Date.new(2026, 2, 10), first_payment_on: Date.new(2026, 3, 1)
    )
    plan = CreditCardInstallmentPlan.find(plan.id)

    assert_equal [ Date.new(2026, 3, 2), Date.new(2026, 3, 31), Date.new(2026, 5, 5) ], (1..3).map { |n| plan.payment_on_for(n) }
  end

  test "a recorded statement replaces the usual one near it, even across a month end" do
    @account.credit_card.update!(closing_day: 3, due_day: 13)
    record "2026-05-28", "2026-06-05"

    closings = card.statement_schedule.closing_between(Date.new(2026, 5, 1), Date.new(2026, 7, 31)).map(&:closing_on)

    assert_equal [ Date.new(2026, 5, 3), Date.new(2026, 5, 28), Date.new(2026, 7, 3) ], closings
  end

  test "a card with no usual days still uses the recorded dates" do
    @account.credit_card.update!(closing_day: nil, due_day: nil)
    record "2026-02-19", "2026-03-02"

    assert_equal Date.new(2026, 3, 1), card.installment_first_payment_on(Date.new(2026, 2, 10))
    assert_equal Date.new(2026, 5, 1), card.installment_first_payment_on(Date.new(2026, 4, 10))
  end

  test "a new due date moves the installment that is due on it" do
    travel_to Date.new(2026, 2, 10) do
      plan = @account.credit_card_installment_plans.create!(
        name: "TV", total_amount: 200, installments_count: 2, purchased_on: Date.current, first_payment_on: Date.new(2026, 3, 4)
      )
      plan.post_remaining_installments!

      record "2026-02-19", "2026-03-09"

      assert_equal [ Date.new(2026, 3, 9), Date.new(2026, 4, 5) ],
        plan.charge_transactions.reload.sort_by(&:installment_number).map { |charge| charge.entry.reload.date }
    end
  end

  private
    def record(closing_on, due_on)
      @account.credit_card_billing_cycles.create!(closing_on: closing_on, due_on: due_on)
    end

    def card
      Account.find(@account.id).credit_card
    end
end
