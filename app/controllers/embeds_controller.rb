class EmbedsController < ApplicationController
  LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)
  before_action do
    @seo_noindex = true
    response.headers.delete("X-Frame-Options")
    response.headers["X-Robots-Tag"] = "noindex, follow"
    response.headers["Cache-Control"] = "no-store"
    response.headers["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors *; base-uri 'none'; form-action https://suelog.jp"
  end
  rate_limit to: 120, within: 1.minute, store: LIMIT_STORE, by: -> { AffiliateClicks::Traffic.identity(request) },
    with: -> { render plain: "しばらくしてから再度お試しください。", status: :too_many_requests }

  def shop
    @shop = Shop.approved.select(:id, :name, :nearest_station, :smoking_area, :smoking_type, :smoking_area_2, :smoking_type_2,
      :smoking_unverified, :smoking_condition_schedules, :smoking_hours_text, :updated_at, :last_confirmed_on, :on_hold, :hold_reason).find(params[:id])
    @variant = params[:variant] == "badge" ? "badge" : "card"
    render layout: false
  end

  def area
    directory = GeographicDirectory.new
    @entry = directory.definition("region", params[:slug])
    raise ActionController::RoutingError, "Not Found" unless @entry && directory.published?(@entry)
    @destination = directory.path(@entry)
    # A widget is a small sample, never a second full search result renderer.
    ids = directory.stats(@entry).fetch("ids").take(50)
    @shops = Shop.approved.where(id: ids).select(:id, :name).reorder(:id).limit(5)
    render layout: false
  end

  def search
    render layout: false
  end
end
