class Assistant::Function::UpdateTrip < Assistant::Function
  include LedgerSupport

  class << self
    def name = "update_trip"

    def description
      <<~INSTRUCTIONS
        Changes a trip. Only the fields you pass change. `add_plan_items` adds lines to
        the plan and `remove_plan_item_ids` takes lines away. Get the ids from get_trips.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[trip_id],
      properties: {
        trip_id: { type: "string", description: "Trip ID from get_trips" },
        name: { type: "string", description: "New name" },
        destination: { type: "string", description: "City or country" },
        starts_on: { type: "string", description: "YYYY-MM-DD" },
        ends_on: { type: "string", description: "YYYY-MM-DD" },
        budget: { type: "number", description: "Whole budget" },
        notes: { type: "string", description: "Free text" },
        add_plan_items: {
          type: "array",
          description: "Lines to add to the plan",
          items: {
            type: "object",
            properties: { name: { type: "string" }, amount: { type: "number" }, category_id: { type: "string" } },
            required: %w[name amount],
            additionalProperties: false
          }
        },
        remove_plan_item_ids: { type: "array", items: { type: "string" }, description: "Plan line IDs to remove" }
      }
    )
  end

  private
    def perform(params)
      trip = find_in(family.trips, params["trip_id"], "trip_id", "a trip of this family")
      Trip.transaction do
        trip.assign_attributes(params.slice("name", "destination", "notes"))
        %w[starts_on ends_on].each { |key| trip[key] = date_param(params, key) if params[key].present? }
        trip.budget = amount_param(params, "budget") if params["budget"]
        trip.save!
        trip.items.where(id: Array(params["remove_plan_item_ids"]).grep(UUID)).destroy_all
        Array(params["add_plan_items"]).each do |item|
          trip.items.create!(name: item["name"], amount: amount_param(item, "amount", positive: false), category: family_category(item["category_id"]))
        end
      end

      { success: true, trip: trip_result(trip.reload), message: "Saved the trip #{trip.name}." }
    end
end
