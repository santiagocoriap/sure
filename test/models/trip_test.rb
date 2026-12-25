require "test_helper"

class TripTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @account = @family.accounts.create!(name: "Bank", owner: @user, currency: "USD", balance: 1000, accountable: Depository.new)
    travel_to Date.new(2026, 5, 10)
  end

  test "makes its own tag, or uses the one with its name" do
    assert_difference("@family.tags.count") { assert_equal "Rome", trip(name: "Rome").tag.name }

    existing = @family.tags.create!(name: "Paris", color: "#4da568")
    assert_equal existing, trip(name: "Paris").tag
    assert_not_equal existing, trip(name: "Paris").tag
  end

  test "dates must be in order" do
    record = @family.trips.new(name: "Rome", starts_on: "2026-05-05", ends_on: "2026-05-01")

    assert_not record.valid?
    assert_equal [ "must be on or after the first day" ], record.errors[:ends_on]
  end

  test "a tag of another family is refused" do
    assert_not @family.trips.new(name: "Rome", starts_on: "2026-05-01", ends_on: "2026-05-05", tag: tags(:one)).valid?
  end

  test "counts tagged expenses, future charges apart, and leaves transfers out" do
    rome = trip(budget: 1000)
    tagged rome, 100, on: "2026-04-01"
    tagged rome, 200, on: "2026-05-02", kind: "one_time"
    tagged rome, -50, on: "2026-05-03"
    tagged rome, 300, on: "2026-06-05"
    tagged rome, 999, on: "2026-05-02", kind: "funds_movement"
    create_transaction(account: @account, amount: 77, date: Date.new(2026, 5, 2))

    report = report_for(rome)
    assert_equal [ 250, 300, 550, 450, 55 ], [ report.spent, report.still_to_pay, report.total, report.remaining, report.used_percent ]
    assert_equal({ before: 100, during: 150, after: 300 }, report.by_phase)
    assert_equal 550, report.by_category.sum(&:amount)
    assert_equal 150, report.daily.sum(&:amount)
  end

  test "installments of one purchase are one of the biggest expenses" do
    rome = trip
    tagged rome, 100, on: "2026-06-02", name: "Coat (2/2)"
    tagged rome, 100, on: "2026-05-02", name: "Coat (1/2)"
    tagged rome, 150, on: "2026-05-03", name: "Hotel"

    assert_equal [ [ "Coat", 200, 2 ], [ "Hotel", 150, 1 ] ], report_for(rome).biggest.map { |row| [ row.name, row.amount, row.charges ] }
  end

  test "names a currency without a rate" do
    rome = trip
    tagged rome, 100, on: "2026-05-02", currency: "JPY"

    assert_equal [ [ "JPY" ], 0 ], [ report_for(rome).missing_currencies, report_for(rome).total ]
  end

  test "suggests untagged expenses of its days and adds them without losing tags" do
    rome = trip
    other = @family.tags.create!(name: "Work", color: "#4da568")
    entry = create_transaction(account: @account, amount: 77, date: Date.new(2026, 5, 2), tags: [ other ])
    create_transaction(account: @account, amount: 5, date: Date.new(2026, 6, 2))

    assert_equal [ entry ], report_for(rome).suggestions.to_a
    assert_equal 1, rome.add_entries!(@family.entries.where(id: entry.id))
    assert_equal [ other, rome.tag ].sort, entry.transaction.reload.tags.sort
    assert_empty report_for(rome).suggestions
    assert_equal 0, rome.add_entries!(@family.entries.where(id: entry.id))
  end

  test "a replaced tag takes the trip with it and a deleted one leaves the trip" do
    rome = trip
    replacement = @family.tags.create!(name: "Italy", color: "#4da568")
    rome.tag.replace_and_destroy!(replacement)
    assert_equal replacement, rome.reload.tag

    replacement.destroy!
    assert_nil rome.reload.tag
    assert_equal 0, report_for(rome).total
  end

  test "the plan is the budget when no budget is set" do
    rome = trip(items_attributes: [ { name: "Hotel", amount: 300 }, { name: "Food", amount: 200 }, { name: "", amount: "" } ])

    assert_equal 500, rome.spending_limit
  end

  private
    def trip(name: "Rome", **attributes)
      @family.trips.create!({ name: name, starts_on: "2026-05-01", ends_on: "2026-05-05" }.merge(attributes))
    end

    def report_for(trip) = trip.report(accounts: @user.accessible_accounts)

    def tagged(trip, amount, on:, **options)
      create_transaction(account: @account, amount: amount, date: on.to_date, tags: [ trip.tag ], **options)
    end
end
