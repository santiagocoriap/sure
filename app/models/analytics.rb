# The Analytics page: one set of filters, one dataset and one class for each view.
# See docs/llm-guides/analytics.md for the calculation rules.
module Analytics
  VIEWS = %w[overview spending habits commitments quality].freeze

  # Percent change, or nil when there is nothing to compare with.
  def self.change(current, previous)
    return if current.nil? || previous.nil? || previous.zero?

    ((current - previous) / previous.abs * 100).to_f.round(1)
  end

  def self.median(values)
    sorted = values.sort
    return if sorted.empty?

    middle = sorted.size / 2
    sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
  end
end
