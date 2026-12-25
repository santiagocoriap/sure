class Assistant::Function::GetAnalytics < Assistant::Function
  include LedgerSupport

  class << self
    def name = "get_analytics"

    def description
      <<~INSTRUCTIONS
        The figures behind the Analytics page: income, spending and savings rate with a
        fair comparison, a spending forecast, categories and what changed, top places,
        weekday habits, unusual purchases, card debt by due month and data quality.

        Transfers between the user's own accounts and card payments are not counted.
        A period still running is compared with the same number of days before it.
        A null change means there is nothing to compare with. Use it for questions about
        habits and trends, and get_transactions for single transactions.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      properties: {
        period: { type: "string", enum: Analytics::Filters::PERIODS, description: "Defaults to this_month, or to custom when both dates are given" },
        start_date: { type: "string", description: "YYYY-MM-DD, for custom" },
        end_date: { type: "string", description: "YYYY-MM-DD, for custom" },
        currency: { type: "string", description: "Currency of the figures. Defaults to the family's" },
        account_ids: { type: "array", items: { type: "string" }, description: "Only these accounts" },
        category_ids: { type: "array", items: { type: "string" }, description: "Only these categories and their subcategories" },
        tag_ids: { type: "array", items: { type: "string" }, description: "Only these tags" }
      }
    )
  end

  private
    def perform(params)
      params = params.merge("period" => "custom") if params["period"].blank? && params["start_date"].present? && params["end_date"].present?
      if params["period"] == "custom" && date_param(params, "end_date") < date_param(params, "start_date")
        raise InvalidInput.new("invalid_end_date", "end_date must be on or after start_date.")
      end

      filters = Analytics::Filters.new(family, params, user: user)
      data = Analytics::Dataset.new(filters, user: user)
      overview = Analytics::Overview.new(data, user: user)
      spending = Analytics::Spending.new(data)
      habits = Analytics::Habits.new(data)
      commitments = Analytics::Commitments.new(data, user: user)
      quality = Analytics::Quality.new(data, user: user)

      {
        period: { from: filters.range.begin, to: filters.range.end, still_running: filters.running? },
        compared_with: data.previous && { from: filters.comparison.begin, to: filters.comparison.end },
        currency: data.currency,
        currencies_without_rate: data.missing_currencies,
        first_transaction_on: data.first_date,
        totals: overview.kpis.to_h { |kpi| [ kpi.key, { value: round(kpi.value), unit: kpi.unit, change_percent: kpi.change } ] },
        spending_forecast: overview.forecast_total,
        months: overview.cash_flow.map { |row| { month: row[:month].strftime("%Y-%m"), income: round(row[:income]), spending: round(row[:spending]), incomplete: row[:partial] } },
        categories: spending.category_totals.map { |row| { name: category_name(row.category), amount: round(row.amount), share_percent: row.share, transactions: row.count, change_percent: row.change } },
        biggest_changes: overview.moves.map { |move| { category: category_name(move.category), difference: round(move.difference) } },
        top_places: spending.merchants.map { |row| { name: row.name, amount: round(row.amount), transactions: row.count } },
        habits: {
          average_by_weekday: habits.weekdays.to_h { |average| [ Date::DAYNAMES[average.key % 7].downcase, round(average.amount) ] },
          no_spend_days: habits.no_spend_days, weekend_share_percent: habits.weekend_share, usual_purchase: round(habits.usual_purchase)
        },
        unusual_purchases: habits.unusual.map { |item| { transaction_id: item.row.transaction_id, name: item.row.name, date: item.row.date, amount: round(item.row.amount), usual_for_category: round(item.usual) } },
        card_debt: { total: round(commitments.total_debt), by_due_month: commitments.by_month.to_h { |month| [ month.month.strftime("%Y-%m"), round(month.values.values.sum(0.to_d)) ] } },
        data_quality: { score: quality.score, problems: quality.checks.reject(&:ok?).to_h { |check| [ check.key, check.count ] } }
      }
    end

    def round(amount) = amount&.to_f&.round(2)
    def category_name(category) = category&.name || Category.uncategorized.name
end
