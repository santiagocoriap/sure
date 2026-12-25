# The first view: how the period is going.
class Analytics::Overview
  Kpi = Data.define(:key, :value, :unit, :change, :good, :trend)
  Move = Data.define(:category, :current, :previous) do
    def difference = current - previous
  end
  Step = Data.define(:kind, :category, :value)

  # A run rate from fewer days than this is a guess.
  MIN_FORECAST_DAYS = 5
  BRIDGE_CATEGORIES = 6

  attr_reader :data

  def initialize(data, user:)
    @data = data
    @user = user
  end

  def kpis
    [
      kpi(:income, good: :up) { |rows| data.income(rows) },
      kpi(:spending, good: :down) { |rows| data.spending(rows) },
      kpi(:left, good: :up) { |rows| data.income(rows) - data.spending(rows) },
      Kpi.new(key: :savings_rate, value: savings_rate(data.current), unit: :percent, change: nil, good: :up,
        trend: data.months.map { |month| savings_rate(data.by_month.fetch(month, [])) || 0 }),
      Kpi.new(key: :per_day, value: per_day(data.current, data.days), unit: :money, good: :down,
        change: data.previous && Analytics.change(per_day(data.current, data.days), per_day(data.previous, filters.comparison.count)),
        trend: monthly { |rows| data.spending(rows) }),
      Kpi.new(key: :runway, value: runway, unit: :months, change: nil, good: :up, trend: [])
    ]
  end

  # nil without income: a rate of nothing is not 0%.
  def savings_rate(rows)
    income = data.income(rows)
    return unless income.positive?

    ((income - data.spending(rows)) / income * 100).to_f.round(1)
  end

  # Months the money in cash and bank accounts lasts at a usual month's spending.
  def runway
    usual = usual_month_spending
    return if filters.narrowed? || usual.nil? || !usual.positive?

    (liquid_money / usual).to_f.round(1)
  end

  def usual_month_spending
    Analytics.median(data.full_months.last(Analytics::Dataset::HISTORY_MONTHS).map { |month| data.spending(data.by_month.fetch(month, [])) })
  end

  # Spending added up day by day, against the period before. The forecast is
  # today's average carried to the end.
  def pace
    so_far = running_total(data.current, filters.range)
    before = data.previous && running_total(data.between(comparison_in_full), comparison_in_full)
    { days: [ filters.full_days, before&.size.to_i ].max, current: so_far, previous: before || [], forecast: forecast(so_far) }
  end

  def forecast_total = forecast(running_total(data.current, filters.range)).last

  def cash_flow
    data.months.map do |month|
      rows = data.by_month.fetch(month, [])
      { month: month, income: data.income(rows), spending: data.spending(rows), partial: data.full_months.exclude?(month) }
    end
  end

  # From income, through the biggest categories, to what is left.
  def bridge
    totals = Analytics::Spending.new(data).category_totals
    top, rest = totals.first(BRIDGE_CATEGORIES), totals.drop(BRIDGE_CATEGORIES)
    steps = [ Step.new(kind: :income, category: nil, value: data.income) ]
    steps += top.map { |row| Step.new(kind: :category, category: row.category, value: -row.amount) }
    steps << Step.new(kind: :other, category: nil, value: -rest.sum(&:amount)) if rest.any?
    steps << Step.new(kind: :left, category: nil, value: data.income - data.spending)
  end

  # Categories that moved the most against the period before.
  def moves(limit = 8)
    return [] if data.previous.nil?

    now, before = [ data.current, data.previous ].map { |rows| rows.select(&:spending?).group_by(&:top_category_id).transform_values { |group| group.sum(&:amount) } }
    (now.keys | before.keys)
      .map { |id| Move.new(category: data.categories[id], current: now.fetch(id, 0.to_d), previous: before.fetch(id, 0.to_d)) }
      .reject { |move| move.difference.zero? }
      .max_by(limit) { |move| move.difference.abs }
      .sort_by { |move| -move.difference }
  end

  private
    attr_reader :user

    def filters = data.filters

    def kpi(key, good:, &figure)
      value = figure.call(data.current)
      Kpi.new(key: key, value: value, unit: :money, change: data.previous && Analytics.change(value, figure.call(data.previous)), good: good, trend: monthly(&figure))
    end

    def monthly(&figure) = data.months.map { |month| figure.call(data.by_month.fetch(month, [])).to_f }

    def per_day(rows, days) = data.spending(rows) / days

    def comparison_in_full
      first = filters.comparison.begin
      first..(filters.running? ? filters.full_range.begin - 1 : filters.comparison.end).clamp(first, first + filters.full_days - 1)
    end

    def running_total(rows, range)
      by_day = rows.select(&:spending?).group_by(&:date)
      total = BigDecimal("0")
      range.map { |date| (total += by_day.fetch(date, []).sum(&:amount)).to_f.round(2) }
    end

    def forecast(so_far)
      return [] unless filters.running? && so_far.size >= MIN_FORECAST_DAYS

      daily = so_far.last / so_far.size
      (so_far.size..filters.full_days).map { |day| (daily * day).round(2) }
    end

    def liquid_money
      user.finance_accounts.visible.where(accountable_type: "Depository").sum(BigDecimal("0")) do |account|
        account.balance_money.exchange_to(data.currency).amount
      rescue Money::ConversionError
        BigDecimal("0")
      end
    end
end
