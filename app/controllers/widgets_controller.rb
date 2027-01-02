class WidgetsController < ApplicationController
  def index
    @seo_noindex = true
    response.headers["X-Robots-Tag"] = "noindex, follow"
    response.headers["Cache-Control"] = "private, no-store"
    @variant = params[:variant] == "badge" ? "badge" : "card"
    if params[:shop_id].present?
      @shop = Shop.approved.select(:id, :name).find(params[:shop_id])
      @title = @shop.name
      @embed_path = embed_shop_path(@shop, variant: @variant)
    elsif params[:area].present?
      directory = GeographicDirectory.new
      entry = directory.definition("region", params[:area])
      raise ActionController::RoutingError, "Not Found" unless entry && directory.published?(entry)
      @title = entry.fetch("label")
      @embed_path = embed_area_path(slug: entry.fetch("slug"))
    else
      @title = "吸えログの店舗検索"
      @embed_path = embed_search_path
    end
  end
end
