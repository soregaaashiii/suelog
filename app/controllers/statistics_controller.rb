class StatisticsController < ApplicationController
  def index
    @metric = params[:metric].presence || "all"
    raise ActionController::RoutingError, "Not Found" unless PublicAreaStatistics::METRICS.key?(@metric)
    statistics = PublicAreaStatistics.new
    @rankings = %w[region station].to_h { |kind| [ kind, statistics.rows(kind: kind, metric: @metric) ] }
    @seo_noindex = @rankings.values.all?(&:empty?)
    @built_at = SeoSnapshot.current_read&.fetch("built_at")
    track_page_view
  end
end
