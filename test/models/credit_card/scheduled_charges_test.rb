require "test_helper"

class CreditCard::ScheduledChargesTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @bank = @family.accounts.create!(name: "Bank", currency: "USD", balance: 1000, accountable: Depository.new)
    @card = @family.accounts.create!(name: "Card", currency: "USD", balance: 0, accountable: CreditCard.new)
    create_transaction(account: @card, date: 20.days.from_now.to_date, amount: 100)
    create_transaction(account: @card, date: 50.days.from_now.to_date, amount: 100)
  end

  test "installments still to be billed are debt in the balance sheet" do
    sheet = BalanceSheet.new(@family)

    assert_equal 200, sheet.liabilities.total
    assert_equal 800, sheet.net_worth
    assert_equal Money.new(1000, "USD"), sheet.gross_worth_money
  end

  test "the net worth line ends at the headline figure" do
    @bank.balances.create!(date: Date.current, balance: 1000, currency: "USD", start_cash_balance: 1000, start_non_cash_balance: 0, flows_factor: 1)

    series = BalanceSheet.new(@family).net_worth_series(period: Period.last_30_days)

    assert_equal BalanceSheet.new(@family).net_worth, series.values.last.value.amount
  end

  test "a billed charge no longer counts as scheduled" do
    charges = CreditCard::ScheduledCharges.new([ @card ])

    assert_equal 200, charges.totals[@card.id]
    assert_equal 100, charges.totals(as_of: 30.days.from_now.to_date)[@card.id]
  end

  test "a past day counts only what was on record then" do
    assert_equal 0, CreditCard::ScheduledCharges.new([ @card ]).total_on(3.days.ago.to_date)
  end
end
