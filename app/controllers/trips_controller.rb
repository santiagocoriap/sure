class TripsController < ApplicationController
  before_action :require_non_guest!, except: %i[index show]
  before_action :set_trip, only: %i[show edit update destroy tag_transactions]

  # Empty plan lines offered under the filled ones.
  SPARE_ITEMS = 3

  def index
    trips = Current.family.trips.newest_first.includes(:tag, items: :category).to_a
    @groups = trips.group_by(&:status)
    @groups[:upcoming]&.reverse!
    @reports = trips.index_with { |trip| trip.report(accounts: visible_accounts) }
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t(".title"), nil ] ]
  end

  def show
    @report = @trip.report(accounts: visible_accounts)
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("trips.index.title"), trips_path ], [ @trip.name, nil ] ]
  end

  def new
    @trip = Current.family.trips.new(currency: Current.family.currency)
    add_spare_items
  end

  def create
    @trip = Current.family.trips.new(trip_params)

    if @trip.save
      redirect_to trip_path(@trip), notice: t(".success")
    else
      add_spare_items
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    add_spare_items
  end

  def update
    if @trip.update(trip_params)
      redirect_to trip_path(@trip), notice: t(".success")
    else
      add_spare_items
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @trip.destroy!
    redirect_to trips_path, notice: t(".success")
  end

  def tag_transactions
    count = @trip.add_entries!(Current.annotatable_entries.where(id: params[:entry_ids]))
    redirect_to trip_path(@trip), notice: t(".success", count: count)
  end

  private
    def set_trip
      @trip = Current.family.trips.find(params[:id])
    end

    def visible_accounts = Current.user.accessible_accounts

    def add_spare_items
      SPARE_ITEMS.times { @trip.items.build }
    end

    def trip_params
      params.require(:trip).permit(
        :name, :destination, :starts_on, :ends_on, :budget, :currency, :icon, :notes, :tag_id,
        items_attributes: %i[id name amount category_id _destroy]
      )
    end
end
