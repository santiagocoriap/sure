class CreditCardPaymentsController < ApplicationController
  def create
    account = writable_accounts.find(params.require(:credit_card_payment)[:account_id])
    raise ActiveRecord::RecordNotFound unless account.credit_card?

    payment = CreditCard::StatementPayment.new(
      account: account,
      amount: payment_params[:amount],
      date: parsed_date,
      source_account: payment_params[:source_account_id].presence && writable_accounts.find(payment_params[:source_account_id]),
      idempotency_key: payment_params[:idempotency_key].presence
    )

    if payment.save
      redirect_to account_path(account, tab: "installments"), notice: t(".success")
    else
      redirect_to account_path(account, tab: "installments"), alert: payment.errors.full_messages.to_sentence
    end
  rescue Money::ConversionError
    redirect_to account_path(account, tab: "installments"), alert: t(".missing_exchange_rate")
  end

  private
    def writable_accounts
      Current.user.accessible_accounts.writable_by(Current.user)
    end

    def parsed_date
      Date.iso8601(payment_params[:date].to_s)
    rescue Date::Error
      nil
    end

    def payment_params
      params.require(:credit_card_payment).permit(:source_account_id, :amount, :date, :idempotency_key)
    end
end
