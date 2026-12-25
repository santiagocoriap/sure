class Assistant::Function::GetTrips < Assistant::Function
  include LedgerSupport

  class << self
    def name = "get_trips"

    def description
      <<~INSTRUCTIONS
        The user's trips with their budget, dates, tag, plan and real cost by category.
        A transaction belongs to a trip when it has the trip's tag.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(properties: { status: { type: "string", enum: %w[current upcoming past], description: "Optional filter" } })
  end

  private
    def perform(params)
      trips = family.trips.newest_first.includes(:tag, :items)
      trips = trips.select { |trip| trip.status.to_s == params["status"] } if params["status"].present?
      { trips: trips.map { |trip| trip_result(trip) } }
    end
end
