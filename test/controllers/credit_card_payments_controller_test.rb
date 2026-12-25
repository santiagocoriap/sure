require "test_helper"

class CreditCardPaymentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    @card = accounts(:credit_card)
    @bank = accounts(:depository)
  end

  test "records one transfer for the whole amount" do
    assert_difference "Transfer.count", 1 do
      pay amount: "250.50", source_account_id: @bank.id
    end

    assert_redirected_to account_path(@card, tab: "installments")
    transfer = Transfer.order(:created_at).last
    assert_equal @bank, transfer.from_account
    assert_equal @card, transfer.to_account
    assert transfer.outflow_transaction.cc_payment?
    assert_equal BigDecimal("-250.50"), transfer.inflow_transaction.entry.amount
  end

  test "records only the card side with no source account" do
    assert_no_difference "Transfer.count" do
      assert_difference -> { @card.entries.count }, 1 do
        pay amount: "100"
      end
    end
    assert @card.entries.order(:created_at).last.transaction.cc_payment?
  end

  test "refuses a payment with no amount or a wrong date" do
    assert_no_difference "Entry.count" do
      pay amount: "0"
      pay amount: "10", date: "nonsense"
    end
    assert flash[:alert].present?
  end

  test "does not touch another family's card" do
    other = families(:empty).accounts.create!(name: "Other", currency: "USD", balance: 0, accountable: CreditCard.new)
    post credit_card_payments_path, params: { credit_card_payment: { account_id: other.id, amount: 5, date: Date.current } }
    assert_response :not_found
  end

  private
    def pay(date: Date.current, **attributes)
      post credit_card_payments_path, params: { credit_card_payment: { account_id: @card.id, date: date, **attributes } }
    end
end
