module AnalyticsHelper
  CHART_COLORS = {
    current: "var(--color-blue-500)",
    previous: "var(--color-gray-400)",
    income: "var(--color-success)",
    spending: "var(--color-destructive)",
    other: "var(--color-gray-400)"
  }.freeze

  # Fixed order, checked for colour blindness. A series past the last one joins "Other".
  # Written in full, because Tailwind drops a colour it does not find in the source.
  SERIES_COLORS = %w[
    var(--color-blue-500) var(--color-yellow-500) var(--color-violet-600) var(--color-green-500) var(--color-fuchsia-500)
  ].freeze

  # One hue, from the empty square to the busiest day.
  CALENDAR_COLORS = [
    "var(--color-surface-inset)",
    *[ 25, 50, 75 ].map { |part| "color-mix(in oklab, var(--color-blue-600) #{part}%, var(--color-container))" },
    "var(--color-blue-600)"
  ].freeze

  def analytics_chart(kind, data, currency:, height: "h-64")
    tag.div(
      class: class_names("w-full min-w-0 privacy-sensitive", height),
      data: {
        controller: "analytics-chart",
        analytics_chart_kind_value: kind,
        analytics_chart_currency_value: currency_format_values(currency).to_json,
        analytics_chart_data: data.to_json
      }
    )
  end

  # A month name alone repeats after a year.
  def analytics_month_label(month, months) = l(month, format: months.size > 12 ? "%b %y" : "%b")

  # Cents say nothing about amounts of a thousand or more.
  def analytics_money(amount, currency)
    money = Money.new(amount, currency)
    amount.abs >= 1000 ? money.format(precision: 0) : money.format
  end

  def analytics_category(category) = category || Category.uncategorized

  # The transactions behind a figure, with the filters of the page.
  def analytics_transactions_path(filters, range: filters.range, category: nil, **query)
    names = category ? [ category.filter_value ] : filters.family.categories.where(id: filters.category_ids).pluck(:name)
    transactions_path(q: {
      start_date: range.begin.iso8601,
      end_date: range.end.iso8601,
      account_ids: filters.account_ids,
      categories: names,
      tags: filters.family.tags.where(id: filters.tag_ids).pluck(:name)
    }.merge(query).compact_blank)
  end

  def analytics_month_range(month, filters)
    month..[ month.end_of_month, filters.range.end ].min
  end

  # A pill such as "↑ 12%". `good` is the direction that helps the user.
  def analytics_change_pill(change, good:, title: nil)
    return if change.nil?

    direction = change.round.zero? ? :flat : (change.positive? ? :up : :down)
    tone = direction == :flat ? :neutral : (direction == good ? :success : :error)
    label = t("analytics.change.#{direction}", percent: number_with_delimiter(change.abs.round))
    render DS::Pill.new(label: label, tone: tone, marker: false, title: title)
  end

  def analytics_kpi_value(kpi, currency)
    return t("analytics.no_value") if kpi.value.nil?

    case kpi.unit
    when :money then analytics_money(kpi.value, currency)
    when :percent then number_to_percentage(kpi.value, precision: 0)
    when :months then t("analytics.months", count: number_with_precision(kpi.value, precision: 1))
    end
  end

  def analytics_range_label(range)
    "#{l(range.begin, format: :short_with_year)} – #{l(range.end, format: :short_with_year)}"
  end
end
