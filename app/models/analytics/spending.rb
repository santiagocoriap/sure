# The second view: where the money goes.
class Analytics::Spending
  CategoryRow = Data.define(:category, :amount, :count, :share, :change, :trend)
  NamedTotal = Data.define(:name, :amount, :count, :share)
  SizeGroup = Data.define(:from, :to, :count, :amount, :share)

  STACKED_CATEGORIES = 5
  OTHER = "other"

  def initialize(data)
    @data = data
  end

  # Subcategories are added to their parent.
  def category_totals
    @category_totals ||= begin
      before = data.previous && spent(data.previous).group_by(&:top_category_id).transform_values { |rows| sum(rows) }
      grouped(&:top_category_id).map do |id, rows|
        amount = sum(rows)
        CategoryRow.new(
          category: data.categories[id], amount: amount, count: rows.size, share: share(amount),
          change: before && Analytics.change(amount, before[id]),
          trend: data.months.map { |month| (monthly_by_category.dig(month, id) || 0).to_f }
        )
      end.sort_by { |row| [ -row.amount, row.category&.name.to_s ] }
    end
  end

  # Months stacked by category. The biggest of those months get a
  # segment, so a category keeps its place when the period changes.
  def by_month
    totals = Hash.new(0.to_d)
    monthly_by_category.each_value { |month| month.each { |id, amount| totals[id] += amount } }
    top = totals.sort_by { |_id, amount| -amount }.first(STACKED_CATEGORIES).map(&:first)

    {
      keys: top.map { |id| { id: id.to_s, category: data.categories[id] } } + (totals.size > top.size ? [ { id: OTHER, category: nil } ] : []),
      rows: data.months.map do |month|
        amounts = monthly_by_category.fetch(month, {})
        values = top.to_h { |id| [ id.to_s, amounts.fetch(id, 0).to_f ] }
        values[OTHER] = amounts.except(*top).values.sum(0.to_d).to_f if totals.size > top.size
        { month: month, values: values }
      end
    }
  end

  # The merchant when there is one, else the name without reference numbers.
  def merchants(limit = 10)
    named_totals(limit) { |row| row.merchant.presence || self.class.clean_name(row.name) }
  end

  def accounts(limit = 8)
    names = data.filters.family.accounts.pluck(:id, :name).to_h
    named_totals(limit) { |row| names[row.account_id] }
  end

  # Groups are powers of ten cut at 2 and 5, which fits any currency.
  def sizes
    amounts = spent.map(&:amount).select(&:positive?)
    return [] if amounts.empty?

    edges = steps(amounts.min, amounts.max)
    edges.each_cons(2).map do |from, to|
      inside = amounts.select { |amount| amount >= from && amount < to }
      SizeGroup.new(from: from, to: to, count: inside.size, amount: inside.sum(0.to_d), share: share(inside.sum(0.to_d)))
    end
  end

  # "MERCADO PAGO *1234" and "Mercado Pago 5678" are one place; "Bike (3/6)" is one purchase.
  def self.clean_name(name)
    name.to_s.sub(CreditCard::PaymentAllocation::INSTALLMENT_NAME, "").gsub(/[*#]?\d{3,}/, "").squish.presence&.then { |text| text == text.upcase ? text.titleize : text } || name
  end

  private
    attr_reader :data

    def spent(rows = data.current) = rows.select(&:spending?)
    def sum(rows) = rows.sum(BigDecimal("0"), &:amount)
    def whole = @whole ||= data.spending
    def share(amount) = whole.positive? ? (amount / whole * 100).to_f.round(1) : 0.0
    def grouped(&) = spent.group_by(&)

    def monthly_by_category
      @monthly_by_category ||= data.months.index_with do |month|
        spent(data.by_month.fetch(month, [])).group_by(&:top_category_id).transform_values { |rows| sum(rows) }
      end
    end

    def named_totals(limit)
      spent.group_by { |row| yield(row).to_s.downcase }.map do |_key, rows|
        NamedTotal.new(name: yield(rows.first), amount: sum(rows), count: rows.size, share: share(sum(rows)))
      end.max_by(limit, &:amount)
    end

    def steps(low, high)
      power = 10.to_d**Math.log10(low).floor
      edges = []
      until edges.any? && edges.last > high
        [ 1, 2, 5 ].each { |factor| edges << (power * factor) }
        power *= 10
      end
      first = edges.rindex { |edge| edge <= low }
      last = edges.index { |edge| edge > high }
      edges[first..last]
    end
end
