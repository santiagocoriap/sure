# Every reportable transaction behind the Analytics page, read once. All
# figures come from these rows, so two charts on a page cannot disagree, and the
# row rules are those of the income statement, so the page agrees with Reports.
class Analytics::Dataset
  include IncomeStatement::ScopedTransactionsQuery

  HISTORY_MONTHS = 12

  Row = Data.define(:transaction_id, :entry_id, :date, :name, :merchant, :amount, :currency, :kind, :account_id, :category_id, :parent_category_id) do
    def spending? = kind == "expense"
    def income? = kind == "income"
    def top_category_id = parent_category_id || category_id
    def month = date.beginning_of_month
  end

  attr_reader :filters

  def initialize(filters, user:, currency: filters.currency)
    @filters = filters
    @family = filters.family
    @user = user
    @currency = currency
  end

  def currency = @currency

  # From the start of the history (or of the comparison) until today.
  def rows
    load_rows
    @rows
  end

  # Currencies left out because no exchange rate is stored.
  def missing_currencies
    load_rows
    @missing_currencies
  end

  def between(range) = rows.select { |row| range.cover?(row.date) }
  def current = @current ||= between(filters.range)

  # nil when the history does not cover the whole comparison period: half a
  # period is not a fair comparison.
  def previous
    return unless comparable?

    @previous ||= between(filters.comparison)
  end

  def comparable? = first_date.present? && first_date <= filters.comparison.begin

  def spending(rows = current) = total(rows, :spending?)
  def income(rows = current) = total(rows, :income?)

  # The first date with data on the user's accounts, whatever the filters.
  def first_date
    return @first_date if defined?(@first_date)

    @first_date = Entry.where(account_id: account_scope, entryable_type: "Transaction").minimum(:date)
  end

  # The last 12 calendar months, or every month of "all time", without those
  # before the first transaction.
  def months
    @months ||= begin
      last = filters.range.end.beginning_of_month
      count = filters.period_key == "all_time" && first_date ? [ months_since(first_date, last), HISTORY_MONTHS ].max : HISTORY_MONTHS
      (0...count).map { |back| last << back }.reverse.select { |month| first_date && month >= first_date.beginning_of_month }
    end
  end

  # Months with data for every one of their days.
  def full_months
    months.select { |month| month >= first_date && month.end_of_month <= Date.current }
  end

  # Days of the period since the first transaction. Earlier days have no data,
  # which is not the same as no spending.
  def days
    return filters.days if first_date.nil?

    [ (filters.range.end - [ filters.range.begin, first_date ].max).to_i + 1, 1 ].max
  end

  def by_month = @by_month ||= rows.group_by(&:month)

  def categories
    @categories ||= @family.categories.index_by(&:id)
  end

  private
    attr_reader :user

    def months_since(date, last) = (last.year * 12 + last.month) - (date.year * 12 + date.month) + 1

    def total(rows, test) = rows.sum(BigDecimal("0")) { |row| row.public_send(test) ? row.amount : 0 }

    def load_rows
      return if @rows

      loaded = ActiveRecord::Base.connection.select_all(query_sql).to_a
      unconverted, converted = loaded.partition { |row| row["amount"].nil? }
      @missing_currencies = unconverted.map { |row| row["currency"] }.uniq.sort
      @rows = converted.map do |row|
        Row.new(**row.symbolize_keys, date: row["date"].to_date, amount: row["amount"].to_d.abs)
      end
    end

    def query_sql
      ActiveRecord::Base.sanitize_sql_array([ <<~SQL, sql_params ])
        SELECT at.id AS transaction_id, ae.id AS entry_id, ae.date, ae.name, m.name AS merchant, ae.currency,
          #{converted_amount_sql("at")} AS amount,
          #{classification_sql("at")} AS kind,
          ae.account_id, at.category_id, c.parent_id AS parent_category_id
        FROM (#{scope.to_sql}) at
        #{entries_join_sql("at")}
        #{accounts_join_sql}
        LEFT JOIN categories c ON c.id = at.category_id
        LEFT JOIN merchants m ON m.id = at.merchant_id
        WHERE #{reportable_conditions_sql("at")}
        ORDER BY ae.date, ae.id
      SQL
    end

    def scope
      transactions = @family.transactions.visible.excluding_pending.merge(Entry.excluding_scheduled).in_period(loaded_period)
      transactions = transactions.where(entries: { account_id: filters.account_ids }) if filters.account_ids.any?
      transactions = transactions.with_any_tag(filters.tag_ids) if filters.tag_ids.any?
      transactions = transactions.where(category_id: category_scope) if filters.category_ids.any?
      transactions
    end

    # A parent category stands for its subcategories too.
    def category_scope
      @family.categories.where(id: filters.category_ids).or(@family.categories.where(parent_id: filters.category_ids)).select(:id)
    end

    def loaded_period
      last = filters.range.end
      first = [ last.beginning_of_month << (HISTORY_MONTHS - 1), last - 1.year, filters.range.begin, filters.comparison.begin ].min
      Period.custom(start_date: first, end_date: last)
    end

    def account_scope = user.finance_accounts.select(:id)

    def sql_params
      @included_account_ids ||= user.finance_accounts.pluck(:id)
      base_sql_params(target_currency: currency, included_account_ids: @included_account_ids.presence || [ nil ])
    end
end
