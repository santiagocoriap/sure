# Input checks shared by the tools that write accounts, cards and trips.
module Assistant::Function::LedgerSupport
  UUID = /\A\h{8}-(\h{4}-){3}\h{12}\z/

  InvalidInput = Class.new(StandardError) do
    attr_reader :key

    def initialize(key, message)
      @key = key
      super(message)
    end
  end

  def strict_mode? = false

  # Every refusal comes back as a result the model can read and correct.
  def call(params = {})
    perform(params)
  rescue InvalidInput => e
    error(e.key, e.message)
  rescue ActiveRecord::RecordInvalid => e
    error("validation_failed", e.record.errors.full_messages.join("; "))
  rescue Money::ConversionError => e
    error("missing_exchange_rate", "No exchange rate from #{e.from_currency} to #{e.to_currency}. Nothing was changed.")
  end

  private
    def error(key, message) = { success: false, error: key, message: message }

    def writable_account(id, key: "account_id")
      find_in(family.accounts.writable_by(user), id, key, "an account this user can change")
    end

    def writable_card(id, key: "account_id")
      account = writable_account(id, key: key)
      raise InvalidInput.new("not_a_credit_card", "#{account.name} is not a credit card.") unless account.credit_card?

      account
    end

    def find_in(scope, id, key, description)
      record = scope.find_by(id: id) if id.to_s.match?(UUID)
      record || raise(InvalidInput.new("invalid_#{key}", "#{key} is not #{description}."))
    end

    def family_category(id) = id.presence && find_in(family.categories, id, "category_id", "a category of this family")

    def family_tag_ids(ids, key)
      Array(ids).map { |id| find_in(family.tags, id, key, "a tag of this family").id }.uniq
    end

    def date_param(params, key, default: nil)
      return default if params[key].blank? && default

      Date.iso8601(params[key].to_s)
    rescue Date::Error
      raise InvalidInput.new("invalid_#{key}", "#{key} must be an ISO 8601 date (YYYY-MM-DD).")
    end

    def amount_param(params, key, positive: true)
      amount = BigDecimal(params[key].to_s)
      return amount if amount.finite? && (!positive || amount.positive?)

      raise ArgumentError
    rescue ArgumentError
      raise InvalidInput.new("invalid_#{key}", "#{key} must be a#{" positive" if positive} number.")
    end

    def currency_param(params, default)
      code = (params["currency"].presence || default).to_s.upcase
      Money::Currency.new(code)
      code
    rescue Money::Currency::UnknownCurrencyError, ArgumentError
      raise InvalidInput.new("invalid_currency", "currency must be a valid ISO 4217 code.")
    end

    def money(amount, currency) = { amount: amount.to_d.round(2).to_s, currency: currency, formatted: Money.new(amount, currency).format }

    def account_result(account)
      {
        id: account.id, name: account.name, type: account.accountable_type, subtype: account.subtype,
        status: account.status, balance: money(account.balance, account.currency)
      }
    end

    def statement_result(statement, currency)
      {
        closing_on: statement.closing_on, due_on: statement.due_on, paid: statement.paid?,
        total: money(statement.total, currency), unpaid: money(statement.unpaid, currency),
        charges: statement.lines.map do |line|
          { transaction_id: line.entry.entryable_id, name: line.entry.name, date: line.entry.date, amount: money(line.amount, currency), unpaid: money(line.unpaid, currency), paid: line.paid? }
        end
      }
    end

    def trip_result(trip)
      report = trip.report(accounts: user.accessible_accounts)
      {
        id: trip.id, name: trip.name, destination: trip.destination, starts_on: trip.starts_on, ends_on: trip.ends_on,
        status: trip.status, tag: trip.tag && { id: trip.tag.id, name: trip.tag.name },
        budget: trip.spending_limit && money(trip.spending_limit, trip.currency),
        cost: money(report.total, trip.currency), still_to_pay: money(report.still_to_pay, trip.currency),
        remaining: report.remaining && money(report.remaining, trip.currency), cost_per_day: money(report.cost_per_day, trip.currency),
        transactions: report.rows.size, currencies_without_rate: report.missing_currencies,
        categories: report.by_category.map { |row| { name: row.category&.name || Category.uncategorized.name, amount: money(row.amount, trip.currency), planned: row.planned && money(row.planned, trip.currency) } },
        plan: trip.items.map { |item| { id: item.id, name: item.name, amount: money(item.amount, trip.currency), category_id: item.category_id } }
      }
    end
end
