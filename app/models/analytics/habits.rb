# The third view: when the money goes, and what stands out.
class Analytics::Habits
  Day = Data.define(:date, :amount, :level)
  Average = Data.define(:key, :amount, :highest)
  Unusual = Data.define(:row, :category, :usual) do
    def times = (row.amount / usual).to_f.round(1)
  end

  LEVELS = 4
  MIN_SAMPLES = 5
  # Turns the median absolute deviation into a standard deviation.
  MAD_SCALE = 1.4826

  def initialize(data)
    @data = data
  end

  # One square for each day with data in the last 12 months. The colour is the
  # day's quarter among the days with spending, so one big purchase does not
  # make every other day look empty.
  def calendar
    @calendar ||= begin
      first = data.months.last(Analytics::Dataset::HISTORY_MONTHS).first
      if first
        limits = quarters(daily.values.select(&:positive?))
        ([ first, data.first_date ].max..data.filters.range.end).map do |date|
          amount = daily.fetch(date, 0.to_d)
          Day.new(date: date, amount: amount, level: amount.positive? ? 1 + limits.count { |limit| amount > limit } : 0)
        end
      else
        []
      end
    end
  end

  # What an average Monday costs, Mondays without spending included.
  def weekdays = averages((1..7).to_a, &:cwday)

  # The 31st is divided by the months that have one.
  def month_days = averages((1..31).to_a, &:day)

  def no_spend_days = period_days.count { |day| day.amount.zero? }

  def longest_quiet_run
    period_days.chunk_while { |a, b| a.amount.zero? && b.amount.zero? }.select { |run| run.first.amount.zero? }.map(&:size).max || 0
  end

  def weekend_share
    total = data.spending
    return if total.zero?

    (data.current.select { |row| row.spending? && row.date.on_weekend? }.sum(0.to_d, &:amount) / total * 100).to_f.round
  end

  def usual_purchase = Analytics.median(data.current.select(&:spending?).map(&:amount))

  # Purchases far above what their category usually costs. The usual figure
  # comes from every purchase loaded, so a new category is not flagged.
  def unusual(limit = 6)
    samples = data.rows.select { |row| row.spending? && row.category_id }.group_by(&:category_id)
    data.current.filter_map do |row|
      next unless row.spending?

      amounts = samples.fetch(row.category_id, []).map(&:amount)
      next if amounts.size < MIN_SAMPLES

      usual = Analytics.median(amounts)
      spread = Analytics.median(amounts.map { |amount| (amount - usual).abs }) * MAD_SCALE
      next if row.amount <= [ usual + (3 * spread), usual * 2 ].max || repeated?(row)

      Unusual.new(row: row, category: data.categories[row.category_id], usual: usual)
    end.max_by(limit, &:times)
  end

  private
    attr_reader :data

    def daily
      @daily ||= data.rows.select(&:spending?).group_by(&:date).transform_values { |rows| rows.sum(0.to_d, &:amount) }
    end

    # A bill that comes back at about the same price is large, not unusual.
    def repeated?(row)
      @by_place ||= data.rows.select(&:spending?).group_by { |other| place(other) }
      @by_place.fetch(place(row)).any? { |other| other.date != row.date && other.amount.between?(row.amount / 2, row.amount * 2) }
    end

    def place(row) = Analytics::Spending.clean_name(row.name).downcase

    def period_days = @period_days ||= calendar.select { |day| data.filters.range.cover?(day.date) }

    def quarters(amounts)
      sorted = amounts.sort
      return [] if sorted.empty?

      (1...LEVELS).map { |part| sorted[(sorted.size * part / LEVELS.to_f).ceil - 1] }
    end

    def averages(keys, &key)
      groups = calendar.group_by { |day| key.call(day.date) }
      amounts = keys.index_with { |k| (days = groups[k]) ? days.sum(0.to_d, &:amount) / days.size : nil }
      highest = amounts.compact.max_by(&:last)&.first
      amounts.map { |k, amount| Average.new(key: k, amount: amount, highest: k == highest && amount.positive?) }
    end
end
