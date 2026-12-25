class AnalyticsController < ApplicationController
  def index
    @view = Analytics::VIEWS.include?(params[:view]) ? params[:view] : Analytics::VIEWS.first
    @filters = Analytics::Filters.new(Current.family, filter_params, user: Current.user)
    @data = Analytics::Dataset.new(@filters, user: Current.user)
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t(".title"), nil ] ]
  end

  private
    def filter_params
      params.permit(:period, :currency, :start_date, :end_date, account_ids: [], category_ids: [], tag_ids: [])
    end
end
