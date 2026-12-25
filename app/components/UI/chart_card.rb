# The frame of one chart: a title that explains the chart on hover or focus, an
# optional figure, the chart, and the same figures as a table for screen readers.
#
#   <%= render UI::ChartCard.new(title: t(".pace"), hint: t(".pace_hint"), figure: money) do %>
#     <%= analytics_chart(:pace, data) %>
#   <% end %>
class UI::ChartCard < ApplicationComponent
  renders_one :aside

  attr_reader :title, :hint, :figure, :note, :legend, :table, :html_class

  # @param legend [Array<Hash>] { name:, color:, dashed: }, for two series or more
  # @param table [Array<Array>] the heading row and then the figures
  def initialize(title:, hint:, figure: nil, note: nil, legend: [], table: nil, class: nil)
    @title = title
    @hint = hint
    @figure = figure
    @note = note
    @legend = legend
    @table = table
    @html_class = binding.local_variable_get(:class)
  end
end
