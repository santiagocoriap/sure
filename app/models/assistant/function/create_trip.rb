class Assistant::Function::CreateTrip < Assistant::Function
  include LedgerSupport

  class << self
    def name = "create_trip"

    def description
      <<~INSTRUCTIONS
        Creates a trip with its own dates, budget and optional plan. Each trip has a
        tag. An existing tag with the trip's name is used, else a new one is made.
        Add the tag to transactions with bulk_update_transactions to put them on the trip.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[name starts_on ends_on],
      properties: {
        name: { type: "string", description: "Trip name" },
        destination: { type: "string", description: "City or country" },
        starts_on: { type: "string", description: "First day, YYYY-MM-DD" },
        ends_on: { type: "string", description: "Last day, YYYY-MM-DD" },
        budget: { type: "number", description: "Whole budget. Without it, the plan adds up to the budget" },
        currency: { type: "string", description: "ISO 4217 code for the budget and the totals. Defaults to the family's currency" },
        tag_id: { type: "string", description: "Existing tag to use for the trip" },
        icon: { type: "string", enum: Trip::ICONS, description: "Icon" },
        notes: { type: "string", description: "Free text" },
        plan: {
          type: "array",
          description: "What the user expects to pay",
          items: {
            type: "object",
            properties: { name: { type: "string" }, amount: { type: "number" }, category_id: { type: "string" } },
            required: %w[name amount],
            additionalProperties: false
          }
        }
      }
    )
  end

  private
    def perform(params)
      trip = family.trips.new(params.slice("name", "destination", "notes").merge(params.slice("icon").compact_blank))
      trip.assign_attributes(
        starts_on: date_param(params, "starts_on"), ends_on: date_param(params, "ends_on"),
        budget: (amount_param(params, "budget") if params["budget"]), currency: currency_param(params, family.currency),
        tag: params["tag_id"].presence && find_in(family.tags, params["tag_id"], "tag_id", "a tag of this family")
      )
      Array(params["plan"]).each do |item|
        trip.items.build(name: item["name"], amount: amount_param(item, "amount", positive: false), category: family_category(item["category_id"]))
      end
      trip.save!

      { success: true, trip: trip_result(trip), message: "Created the trip #{trip.name}." }
    end
end
