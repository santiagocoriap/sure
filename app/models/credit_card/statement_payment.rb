# One payment to the card, the way a bank takes it: a single transfer for the
# amount paid. CreditCard::PaymentAllocation then works out which purchases and
# installments it covers.
class CreditCard::StatementPayment
  include ActiveModel::Validations

  attr_reader :account, :source_account, :amount, :date, :entry

  validates :date, presence: true
  validates :amount, numericality: { greater_than: 0 }
  validate :source_is_another_account

  # @param source_account [Account, nil] the account the money leaves. Without
  #   one, only the card's debt goes down.
  def initialize(account:, amount:, date: Date.current, source_account: nil, idempotency_key: nil)
    @account = account
    @source_account = source_account
    @amount = amount.to_d
    @date = date
    @idempotency_key = idempotency_key
  end

  def save
    return false unless valid?

    @entry = source_account ? create_transfer : create_card_entry
    true
  end

  private
    attr_reader :idempotency_key

    def source_is_another_account
      errors.add(:base, :same_account, message: "The card cannot pay itself") if source_account == account
    end

    # `amount` is in the card's currency. The transfer takes the amount that
    # leaves the source account.
    def create_transfer
      rate = source_account.currency == account.currency ? nil : exchange_rate
      Transfer::Creator.new(
        family: account.family,
        source_account_id: source_account.id,
        destination_account_id: account.id,
        date: date,
        amount: rate ? (amount / rate).round(Money::Currency.new(source_account.currency).default_precision) : amount,
        exchange_rate: rate,
        idempotency_key: idempotency_key
      ).create.inflow_transaction.entry
    end

    def exchange_rate
      ExchangeRate.find_or_fetch_rate(from: source_account.currency, to: account.currency, date: date)&.rate ||
        raise(Money::ConversionError.new(from_currency: source_account.currency, to_currency: account.currency, date: date))
    end

    def create_card_entry
      account.entries.create!(
        name: I18n.t("credit_cards.installments.card_payment"),
        date: date,
        amount: -amount,
        currency: account.currency,
        entryable: Transaction.new(kind: "cc_payment")
      ).tap do |entry|
        entry.lock_saved_attributes!
        entry.mark_user_modified!
        entry.sync_account_later
      end
    end
end
