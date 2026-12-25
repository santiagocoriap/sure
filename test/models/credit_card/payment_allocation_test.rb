require "test_helper"

class CreditCard::PaymentAllocationTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @card = @family.accounts.create!(name: "Card", currency: "USD", balance: 0, accountable: CreditCard.new(closing_day: 5, due_day: 15))
  end

  test "one payment settles the oldest charges and every installment among them" do
    plan = @card.credit_card_installment_plans.create!(
      name: "Bike", total_amount: 300, installments_count: 3, purchased_on: 3.months.ago.to_date, first_payment_on: 2.months.ago.to_date
    )
    post plan, 1, 40.days.ago.to_date
    create_transaction(account: @card, name: "Groceries", date: 39.days.ago.to_date, amount: 50)
    post plan, 2, 10.days.ago.to_date
    create_transaction(account: @card, name: "Payment", date: 5.days.ago.to_date, amount: -150, kind: "cc_payment")
    @card.update!(balance: 100)

    allocation = CreditCard::PaymentAllocation.new(@card)
    allocation.apply!

    assert_equal [ true, true, false ], allocation.lines.map(&:paid?)
    assert_equal 1, plan.reload.paid_installments
    assert plan.active?
  end

  test "a full payment completes the plan, and removing it reopens the plan" do
    plan = @card.credit_card_installment_plans.create!(
      name: "Lamp", total_amount: 100, installments_count: 1, purchased_on: 2.months.ago.to_date, first_payment_on: 1.month.ago.to_date
    )
    post plan, 1, 10.days.ago.to_date

    CreditCard::PaymentAllocation.new(@card).apply!
    assert plan.reload.completed?

    @card.update!(balance: 100)
    CreditCard::PaymentAllocation.new(@card).apply!
    assert plan.reload.active?
    assert_equal 0, plan.paid_installments
  end

  test "a partial payment leaves the rest of that charge open" do
    create_transaction(account: @card, date: 10.days.ago.to_date, amount: 80)
    @card.update!(balance: 30)

    line = CreditCard::PaymentAllocation.new(@card).lines.sole

    assert line.partly_paid?
    assert_equal 30, line.unpaid
  end

  test "charges still to be billed are open, and an early payment covers the first of them" do
    create_transaction(account: @card, date: 10.days.from_now.to_date, amount: 60)
    create_transaction(account: @card, date: 40.days.from_now.to_date, amount: 60)

    assert_equal [ 60, 60 ], CreditCard::PaymentAllocation.new(@card).lines.map(&:unpaid)

    @card.update!(balance: -60)
    allocation = CreditCard::PaymentAllocation.new(@card)
    assert_equal [ 0, 60 ], allocation.lines.map(&:unpaid)
    assert_equal 60, allocation.total_debt
  end

  test "a payment for one plan settles that plan and not an older charge" do
    create_transaction(account: @card, name: "Older", date: 30.days.ago.to_date, amount: 100)
    plan = @card.credit_card_installment_plans.create!(
      name: "Desk", total_amount: 200, installments_count: 2, purchased_on: 2.months.ago.to_date, first_payment_on: 1.month.ago.to_date
    )
    post plan, 1, 10.days.ago.to_date
    create_transaction(account: @card, name: "Payment - Desk", date: 5.days.ago.to_date, amount: -100, kind: "cc_payment")
      .transaction.update!(credit_card_installment_plan: plan)
    @card.update!(balance: 100)

    lines = CreditCard::PaymentAllocation.new(@card).lines.index_by { |line| line.entry.name }

    assert_not lines["Older"].paid?
    assert lines["Desk (1/2)"].paid?
  end

  private
    def post(plan, number, date)
      entry = create_transaction(account: @card, name: "#{plan.name} (#{number}/#{plan.installments_count})", date: date, amount: 100)
      entry.transaction.update!(credit_card_installment_plan: plan, installment_number: number)
    end
end
