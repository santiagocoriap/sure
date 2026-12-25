require "test_helper"

class AnalyticsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup { sign_in users(:family_admin) }

  Analytics::VIEWS.each do |view|
    test "renders #{view}" do
      get analytics_path(view: view, period: "last_90_days")

      assert_response :success
      assert_select "section h2"
    end
  end

  test "links unusual purchases and possible duplicates to their transaction" do
    account = accounts(:depository)
    category = categories(:food_and_drink)
    6.times { |i| create_transaction(account: account, amount: 10 + i, date: (20 + i).days.ago.to_date, category: category, name: "Lunch #{i}") }
    party = create_transaction(account: account, amount: 900, date: 2.days.ago.to_date, category: category, name: "Party")
    twins = 2.times.map { create_transaction(account: account, amount: 33, date: 3.days.ago.to_date, name: "Twin") }

    get analytics_path(view: "habits", period: "last_90_days")
    assert_select "a[href=?]", transaction_path(party)
    get analytics_path(view: "quality", period: "last_90_days")
    assert_includes twins.map { |twin| transaction_path(twin) }, css_select("a[data-turbo-frame=drawer]").find { |link| link.text.include?("Twin") }["href"]
  end

  test "all time leaves out the card about changes" do
    title = I18n.t("analytics.moves.title")

    get analytics_path(period: "last_90_days")
    assert_includes response.body, title
    get analytics_path(period: "all_time")
    assert_not_includes response.body, title
  end

  test "an unknown view shows the overview" do
    get analytics_path(view: "nope", period: "nope", account_ids: [ "x" ])

    assert_response :success
    assert_select "[data-analytics-chart-kind-value=pace]"
  end

  test "keeps the filters in the view links" do
    account = accounts(:depository)
    get analytics_path(period: "last_month", account_ids: [ account.id ])

    assert_select "a[href=?]", analytics_path(period: "last_month", account_ids: [ account.id ], view: "habits")
  end

  test "a family without transactions sees the empty state" do
    sign_in users(:empty)
    get analytics_path

    assert_response :success
    assert_select "p", text: I18n.t("analytics.index.empty_title")
  end
end
