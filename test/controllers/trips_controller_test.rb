require "test_helper"

class TripsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @trip = @family.trips.create!(name: "Rome", starts_on: 5.days.ago, ends_on: 5.days.from_now, budget: 1000)
  end

  test "lists and shows trips" do
    entry = create_transaction(account: accounts(:depository), amount: 77, date: Date.current, tags: [ @trip.tag ])
    get trips_path
    assert_response :success
    assert_select "a[href=?]", trip_path(@trip)

    get trip_path(@trip)
    assert_response :success
    assert_select "a[href=?]", entry_path(entry)
  end

  test "creates a trip with a plan" do
    assert_difference [ "@family.trips.count", "TripItem.count" ] do
      post trips_path, params: { trip: { name: "Oslo", starts_on: "2026-07-01", ends_on: "2026-07-09", currency: "EUR", items_attributes: { "0" => { name: "Hotel", amount: 500 }, "1" => { name: "", amount: "", category_id: "" } } } }
    end
    assert_redirected_to trip_path(@family.trips.find_by(name: "Oslo"))
  end

  test "shows the form again when dates are wrong" do
    post trips_path, params: { trip: { name: "Oslo", starts_on: "2026-07-09", ends_on: "2026-07-01" } }

    assert_response :unprocessable_entity
  end

  test "edits and deletes" do
    get edit_trip_path(@trip)
    assert_response :success
    patch trip_path(@trip), params: { trip: { name: "Roma" } }
    assert_equal "Roma", @trip.reload.name

    assert_no_difference("Tag.count") { delete trip_path(@trip) }
    assert_redirected_to trips_path
  end

  test "adds transactions, but only those of the family" do
    entry = create_transaction(account: accounts(:depository), amount: 77, date: Date.current)
    foreign_account = families(:empty).accounts.create!(name: "Theirs", owner: users(:empty), currency: "USD", balance: 0, accountable: Depository.new)
    foreign = create_transaction(account: foreign_account, amount: 5, date: Date.current)

    post tag_transactions_trip_path(@trip), params: { entry_ids: [ entry.id, foreign.id ] }

    assert_includes entry.transaction.reload.tags, @trip.tag
    assert_empty foreign.transaction.reload.tags
  end

  test "another family's trip is not found" do
    sign_in users(:empty)
    get trip_path(@trip)

    assert_response :not_found
  end
end
