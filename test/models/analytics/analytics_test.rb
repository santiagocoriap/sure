require "test_helper"

class Analytics::AnalyticsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @account = @family.accounts.create!(name: "Bank", owner: @user, currency: "USD", balance: 1000, cash_balance: 1000, accountable: Depository.new)
    @food = @family.categories.create!(name: "Food", color: "#4da568", lucide_icon: "shapes")
    @snacks = @family.categories.create!(name: "Snacks", color: "#4da568", lucide_icon: "shapes", parent: @food)
    travel_to Date.new(2026, 5, 10)
  end

  test "a running month is compared with the same days of the month before" do
    filters = filters_for(period: "this_month")

    assert_equal Date.new(2026, 5, 1)..Date.new(2026, 5, 10), filters.range
    assert_equal Date.new(2026, 4, 1)..Date.new(2026, 4, 10), filters.comparison
    assert filters.running?
  end

  test "a finished month is compared with the whole month before" do
    filters = filters_for(period: "last_month")

    assert_equal Date.new(2026, 3, 1)..Date.new(2026, 3, 31), filters.comparison
  end

  test "the comparison never runs into the period itself" do
    travel_to Date.new(2026, 3, 30)

    assert_equal Date.new(2026, 2, 1)..Date.new(2026, 2, 28), filters_for(period: "this_month").comparison
  end

  test "all time runs from the first transaction to today and has no comparison" do
    expense 40, on: "2024-11-20"
    expense 60, on: "2026-05-02"

    data = Analytics::Dataset.new(Analytics::Filters.new(@family, { period: "all_time" }, user: @user), user: @user)
    assert_equal Date.new(2024, 11, 20)..Date.new(2026, 5, 10), data.filters.range
    assert_equal 100, data.spending
    assert_nil data.previous
    assert_equal [ Date.new(2024, 11, 1), 19 ], [ data.months.first, data.months.size ]
  end

  test "all time of an empty family is this month" do
    assert_equal Date.new(2026, 5, 1)..Date.new(2026, 5, 10), filters_for(period: "all_time").range
  end

  test "bad parameters fall back to safe ones" do
    filters = filters_for(period: "custom", start_date: "2026-05-09", end_date: "2026-01-01", currency: "XXX", account_ids: [ "1; DROP TABLE" ])

    assert_equal "this_month", filters.period_key
    assert_equal "USD", filters.currency
    assert_empty filters.account_ids
  end

  test "transfers and card payments are not income or spending" do
    expense 40, on: "2026-05-02"
    income 100, on: "2026-05-01"
    expense 500, on: "2026-05-03", kind: "funds_movement"
    expense 300, on: "2026-05-04", kind: "cc_payment"

    data = dataset
    assert_equal 40, data.spending
    assert_equal 100, data.income
  end

  test "totals agree with the income statement" do
    expense 40, on: "2026-05-02", category: @food
    expense 25.5, on: "2026-05-03"
    income 100, on: "2026-05-01"

    period = Period.custom(start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 10))
    statement = @family.income_statement(user: @user)
    assert_equal statement.expense_totals(period: period).total, dataset.spending
    assert_equal statement.income_totals(period: period).total, dataset.income
  end

  test "a foreign amount uses the rate of its own date" do
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: "2026-05-02", rate: 2)
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: "2026-05-04", rate: 3)
    expense 10, on: "2026-05-02", currency: "EUR"
    expense 10, on: "2026-05-04", currency: "EUR"

    assert_equal 50, dataset.spending
  end

  test "an amount without a rate is left out and named" do
    expense 40, on: "2026-05-02"
    expense 10, on: "2026-05-02", currency: "JPY"

    data = dataset
    assert_equal 40, data.spending
    assert_equal [ "JPY" ], data.missing_currencies
  end

  test "changes are nil without a base or without enough history" do
    assert_nil Analytics.change(10, 0)
    assert_nil Analytics.change(10, nil)
    assert_equal(-50.0, Analytics.change(5.to_d, 10.to_d))
    assert_equal 150.0, Analytics.change(5.to_d, -10.to_d)

    expense 40, on: "2026-04-05"
    expense 40, on: "2026-05-02"
    assert_nil dataset.previous
    assert_nil kpi(:spending).change
  end

  test "spending is compared when the history covers the period before" do
    expense 1, on: "2026-03-15"
    expense 40, on: "2026-04-05"
    expense 999, on: "2026-04-20"
    expense 60, on: "2026-05-02"

    assert_equal 50.0, kpi(:spending).change
  end

  test "days before the first transaction do not lower the daily average" do
    expense 100, on: "2026-05-06"

    assert_equal 20, kpi(:per_day, period: "last_12_months").value
  end

  test "savings rate needs income" do
    expense 40, on: "2026-05-02"
    assert_nil kpi(:savings_rate).value

    income 100, on: "2026-05-01"
    assert_equal 60.0, kpi(:savings_rate).value
  end

  test "runway uses the median full month" do
    expense 1, on: "2026-01-01"
    { "2026-02-05" => 200, "2026-03-05" => 100, "2026-04-05" => 5000 }.each { |date, amount| expense amount, on: date }

    # Median of 1, 200, 100 and 5000.
    assert_equal 6.7, kpi(:runway).value
  end

  test "the bridge steps add up to what is left" do
    income 1000, on: "2026-05-01"
    8.times { |i| expense 10 * (i + 1), on: "2026-05-02", category: @family.categories.create!(name: "C#{i}", color: "#4da568", lucide_icon: "shapes") }

    steps = overview.bridge
    assert_equal :other, steps[-2].kind
    assert_equal steps.last.value, steps[0..-2].sum(&:value)
  end

  test "a forecast needs five days and a period that is still running" do
    expense 100, on: "2026-05-02"
    assert_equal 310, overview.forecast_total
    assert_nil overview(period: "last_month").forecast_total

    travel_to Date.new(2026, 5, 4)
    assert_nil overview.forecast_total
  end

  test "subcategories are added to their parent" do
    expense 30, on: "2026-05-02", category: @snacks
    expense 10, on: "2026-05-02", category: @food

    row = Analytics::Spending.new(dataset).category_totals.sole
    assert_equal [ @food, 40, 100.0 ], [ row.category, row.amount, row.share ]
    assert_equal 40, dataset(category_ids: [ @food.id ]).spending
  end

  test "places are added together without their reference numbers" do
    expense 30, on: "2026-05-02", name: "COTO 12345"
    expense 10, on: "2026-05-03", name: "Coto *9988"
    expense 5, on: "2026-05-03", name: "Bike (2/6)"

    places = Analytics::Spending.new(dataset).merchants
    assert_equal [ [ "Coto", 40, 2 ], [ "Bike", 5, 1 ] ], places.map { |place| [ place.name, place.amount, place.count ] }
  end

  test "purchase sizes hold every purchase once" do
    [ 0.5, 1, 9.99, 20, 1500 ].each { |amount| expense amount, on: "2026-05-02" }

    sizes = Analytics::Spending.new(dataset).sizes
    assert_equal 5, sizes.sum(&:count)
    assert_equal dataset.spending, sizes.sum(&:amount)
  end

  test "weekday averages count the days without spending" do
    expense 70, on: "2026-04-27"
    monday = Analytics::Habits.new(dataset).weekdays.first

    # Mondays 27 April and 4 May.
    assert_equal 35, monday.amount
    assert monday.highest
  end

  test "unusual purchases stand far above their category and do not repeat" do
    6.times { |i| expense 10 + i, on: Date.new(2026, 4, 1) + i, category: @food, name: "Lunch #{i}" }
    expense 200, on: "2026-05-02", category: @food, name: "Party"
    expense 150, on: "2026-04-03", category: @food, name: "Box"
    expense 150, on: "2026-05-03", category: @food, name: "Box"

    assert_equal [ "Party" ], Analytics::Habits.new(dataset).unusual.map { |item| item.row.name }
  end

  test "quality finds problems" do
    2.times { expense 40, on: "2026-05-02", name: "Same" }
    card = @family.accounts.create!(name: "Card", owner: @user, currency: "USD", balance: 0, accountable: CreditCard.new)
    checks = Analytics::Quality.new(dataset, user: @user).checks.index_by(&:key)

    assert_equal 2, checks[:uncategorized].count
    assert_equal 1, checks[:possible_duplicates].count
    assert_equal 1, checks[:cards_without_dates].count
    assert_equal [ card ], Analytics::Quality.new(dataset, user: @user).cards_without_dates
  end

  test "card debt is placed in the month it falls due" do
    card = @family.accounts.create!(name: "Card", owner: @user, currency: "USD", balance: 90, accountable: CreditCard.new(statement_close_day: 20, due_day: 5))
    create_transaction(account: card, amount: 60, date: Date.new(2026, 5, 2))
    create_transaction(account: card, amount: 30, date: Date.new(2026, 4, 2))

    commitments = Analytics::Commitments.new(dataset, user: @user)
    assert_equal 90, commitments.total_debt
    assert_equal 90, commitments.by_month.sum { |month| month.values.values.sum }
    assert_equal 60, commitments.by_month.find { |month| month.month == Date.new(2026, 6, 1) }.values[card.id]
  end

  test "an empty family has no figures and no errors" do
    data = dataset
    assert_empty data.months
    assert_empty overview.cash_flow
    assert_empty Analytics::Habits.new(data).calendar
    assert_empty Analytics::Spending.new(data).sizes
    assert_nil Analytics::Quality.new(data, user: @user).score
    assert_nil Analytics::Commitments.new(data, user: @user).currency_index
  end

  test "another user's private account stays out" do
    other = users(:family_admin)
    data = Analytics::Dataset.new(Analytics::Filters.new(other.family, { period: "last_12_months" }), user: other)
    expense 40, on: "2026-05-02"

    assert_not_includes data.rows.map(&:account_id), @account.id
  end

  private
    def filters_for(**params) = Analytics::Filters.new(@family, params)
    def dataset(**params) = Analytics::Dataset.new(filters_for(**params), user: @user)
    def overview(**params) = Analytics::Overview.new(dataset(**params), user: @user)
    def kpi(key, **params) = overview(**params).kpis.find { |kpi| kpi.key == key }

    def expense(amount, on:, name: "Shop", **options)
      create_transaction(account: @account, amount: amount, date: on.to_date, name: name, **options)
    end

    def income(amount, on:) = expense(-amount, on: on, name: "Salary")
end
