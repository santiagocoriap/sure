module TripsHelper
  def trip_color(trip) = trip.tag&.color || AnalyticsHelper::CHART_COLORS[:current]

  def trip_dates(trip)
    first = trip.starts_on.year == trip.ends_on.year ? l(trip.starts_on, format: :short) : l(trip.starts_on, format: :short_with_year)
    "#{first} – #{l(trip.ends_on, format: :short_with_year)}"
  end

  def trip_countdown(trip)
    case trip.status
    when :upcoming then t("trips.starts_in", count: trip.days_until_start)
    when :current then t("trips.day_of", day: trip.current_day, days: trip.days)
    when :past then t("trips.days", count: trip.days)
    end
  end
end
