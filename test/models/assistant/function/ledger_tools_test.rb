require "test_helper"

class Assistant::Function::LedgerToolsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @bank = accounts(:depository)
  end

  test "creates an account and refuses a second one with its name" do
    params = { "name" => "Galicia", "type" => "Depository", "balance" => 500, "currency" => "ars", "subtype" => "checking" }
    result = run_tool("CreateAccount", params)

    assert result[:success], result.inspect
    account = @family.accounts.find(result[:account][:id])
    assert_equal [ 500, "ARS", "checking", @user ], [ account.balance, account.currency, account.subtype, account.owner ]
    assert_equal "already_exists", run_tool("CreateAccount", params)[:error]
  end

  test "creates a credit card with its days" do
    result = run_tool("CreateAccount", "name" => "Visa X", "type" => "CreditCard", "balance" => 0, "credit_limit" => 1000, "closing_day" => 20, "due_day" => 5)
    card = @family.accounts.find(result[:account][:id]).credit_card

    assert_equal [ 1000, 20, 5 ], [ card.credit_limit, card.closing_day, card.due_day ]
  end

  test "reports bad input" do
    assert_equal "invalid_type", run_tool("CreateAccount", "name" => "X", "type" => "Bank", "balance" => 1)[:error]
    assert_equal "invalid_balance", run_tool("CreateAccount", "name" => "X", "type" => "Loan", "balance" => "a lot")[:error]
    assert_equal "invalid_currency", run_tool("CreateAccount", "name" => "X", "type" => "Loan", "balance" => 1, "currency" => "???")[:error]
    assert_equal "invalid_account_id", run_tool("UpdateAccount", "account_id" => "nope")[:error]
    assert_equal "invalid_date", run_tool("CreateTransfer", "from_account_id" => @bank.id, "to_account_id" => manual_account.id, "amount" => 1, "date" => "soon")[:error]
  end

  test "updates an account and turns it off and on" do
    account = manual_account
    assert run_tool("UpdateAccount", "account_id" => account.id, "name" => "Cash box", "balance" => 70, "active" => false)[:success]
    account.reload
    assert_equal [ "Cash box", 70, "disabled" ], [ account.name, account.balance, account.status ]

    run_tool("UpdateAccount", "account_id" => account.id, "active" => true)
    assert account.reload.active?
  end

  test "an account of another family is out of reach" do
    theirs = families(:empty).accounts.create!(name: "Theirs", owner: users(:empty), currency: "USD", balance: 0, accountable: Depository.new)

    assert_equal "invalid_account_id", run_tool("UpdateAccount", "account_id" => theirs.id, "name" => "Mine")[:error]
    assert_equal "Theirs", theirs.reload.name
  end

  test "records a transfer once for one key" do
    params = { "from_account_id" => @bank.id, "to_account_id" => manual_account.id, "amount" => 20, "date" => Date.current.iso8601, "idempotency_key" => "abc" }

    assert_difference("Transfer.count", 1) { 2.times { assert run_tool("CreateTransfer", params)[:success] } }
    assert_equal "idempotency_conflict", run_tool("CreateTransfer", params.merge("amount" => 21))[:error]
  end

  test "pays the next statement of a card and says what it covers" do
    card = credit_card
    create_transaction(account: card, amount: 60, date: 40.days.ago.to_date, name: "Old")
    create_transaction(account: card, amount: 30, date: Date.current, name: "New")

    statements = run_tool("GetCardStatements", "account_id" => card.id)
    assert_equal "90.0", statements[:total_debt][:amount]
    result = run_tool("PayCard", "account_id" => card.id, "from_account_id" => @bank.id)

    assert result[:success], result.inspect
    assert_equal [ "Old" ], result[:now_paid].pluck(:name)
    assert_equal "30.0", result[:debt_after][:amount]
    assert_equal "not_a_credit_card", run_tool("PayCard", "account_id" => @bank.id)[:error]
  end

  test "records and corrects statement dates" do
    card = credit_card
    assert run_tool("SetCardStatement", "account_id" => card.id, "closing_on" => "2026-02-20", "due_on" => "2026-03-02")[:success]
    assert run_tool("SetCardStatement", "account_id" => card.id, "closing_on" => "2026-02-22", "due_on" => "2026-03-04", "replaces_closing_on" => "2026-02-20")[:success]
    assert run_tool("SetCardStatement", "account_id" => card.id, "closing_on" => "2026-03-19", "due_on" => "2026-03-30")[:success]

    assert_equal [ "2026-03-04", "2026-03-30" ], card.credit_card_billing_cycles.order(:due_on).pluck(:due_on).map(&:iso8601)
    assert_equal "validation_failed", run_tool("SetCardStatement", "account_id" => card.id, "closing_on" => "2026-05-19", "due_on" => "2026-05-01")[:error]
  end

  test "adds a purchase in installments" do
    card = credit_card
    result = nil
    assert_difference("card.entries.count", 3) do
      result = run_tool("CreateInstallmentPlan", "account_id" => card.id, "name" => "Bike", "total_amount" => 300, "installments" => 3)
    end
    assert_equal "100.0", result[:plan][:monthly][:amount]
  end

  test "changes many transactions and keeps their other tags" do
    entry = create_transaction(account: @bank, amount: 5, tags: [ tags(:one) ])
    result = run_tool("BulkUpdateTransactions", "transaction_ids" => [ entry.entryable_id, SecureRandom.uuid ], "category_id" => categories(:food_and_drink).id, "add_tag_ids" => [ tags(:two).id ])

    assert_equal [ 1, 1, 1 ], result.values_at(:matched, :categorized, :tags_changed)
    assert_equal 1, result[:not_found].size
    transaction = entry.transaction.reload
    assert_equal categories(:food_and_drink), transaction.category
    assert_equal [ tags(:one), tags(:two) ].sort, transaction.tags.sort
  end

  test "creates, reads and updates a trip" do
    trip = run_tool("CreateTrip", "name" => "Rome", "starts_on" => "2026-05-01", "ends_on" => "2026-05-05", "budget" => 900, "plan" => [ { "name" => "Hotel", "amount" => 400 } ])[:trip]
    updated = run_tool("UpdateTrip", "trip_id" => trip[:id], "budget" => 1000, "remove_plan_item_ids" => [ trip[:plan].first[:id] ], "add_plan_items" => [ { "name" => "Food", "amount" => 100 } ])

    assert_equal "1000.0", updated[:trip][:budget][:amount]
    assert_equal [ "Food" ], updated[:trip][:plan].pluck(:name)
    assert_equal [ "Rome" ], run_tool("GetTrips")[:trips].pluck(:name)
  end

  test "analytics returns plain data" do
    result = run_tool("GetAnalytics", "period" => "last_90_days")

    assert_equal "USD", result[:currency]
    assert result[:totals].key?(:savings_rate)
    assert JSON.generate(result)
    assert_equal Date.new(2026, 1, 1), run_tool("GetAnalytics", "start_date" => "2026-01-01", "end_date" => "2026-01-31").dig(:period, :from)
    assert_equal "invalid_end_date", run_tool("GetAnalytics", "period" => "custom", "start_date" => "2026-02-01", "end_date" => "2026-01-01")[:error]
  end

  test "guests get the read tools only" do
    names = Assistant.function_classes(User.new(role: "guest", family: @family)).map(&:name)

    assert_includes names, "get_trips"
    assert_not_includes names, "create_account"
  end

  private
    def run_tool(name, params = {}) = Assistant::Function.const_get(name).new(@user).call(params)

    def manual_account
      @manual_account ||= @family.accounts.create!(name: "Box", owner: @user, currency: "USD", balance: 50, cash_balance: 50, accountable: Depository.new)
    end

    def credit_card
      @family.accounts.create!(name: "Test card", owner: @user, currency: "USD", balance: 90, accountable: CreditCard.new(statement_close_day: 20, due_day: 5))
    end
end
