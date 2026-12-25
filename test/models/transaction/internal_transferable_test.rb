require "test_helper"

class Transaction::InternalTransferableTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @entry = entries(:transaction)
    @transaction = @entry.transaction
    @internal = @family.categories.create!(name: "Own moves", color: "#444CE7", lucide_icon: "shapes", internal_transfer: true)
  end

  test "a transaction put in an internal transfer category leaves income and expense" do
    @transaction.update!(kind: "standard", category: nil)
    period = Period.custom(start_date: @entry.date, end_date: @entry.date)
    before = IncomeStatement.new(@family).expense_totals(period: period).total

    @transaction.update!(category: @internal)

    assert @transaction.funds_movement?
    assert_equal before - @entry.amount, IncomeStatement.new(@family.reload).expense_totals(period: period).total
  end

  test "moving it to an ordinary category makes it count again" do
    @transaction.update!(kind: "standard", category: @internal)
    @transaction.update!(category: categories(:food_and_drink))
    assert @transaction.standard?
  end

  test "a kind the user picks by hand wins over the category" do
    @transaction.update!(category: @internal)
    @transaction.update!(kind: "standard")
    assert @transaction.reload.standard?
  end

  test "flagging a category converts its transactions, and unflagging reverts them" do
    category = categories(:food_and_drink)
    @transaction.update!(kind: "standard", category: category)

    category.update!(internal_transfer: true)
    assert @transaction.reload.funds_movement?

    category.update!(internal_transfer: false)
    assert @transaction.reload.standard?
  end

  test "a bulk category change follows the flag" do
    @transaction.update!(kind: "standard", category: nil)
    Transaction.reassign_category!(Transaction.where(id: @transaction.id), @internal.id)
    assert @transaction.reload.funds_movement?
  end

  test "one-time transactions keep their kind" do
    @transaction.update!(kind: "one_time")
    @transaction.update!(category: @internal)
    assert @transaction.one_time?
  end
end
