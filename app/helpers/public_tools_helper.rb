module PublicToolsHelper
  def public_tools_context
    return unless request.get? && %w[index show].include?(action_name) &&
      %w[home shops geographies shop_discovery articles statistics].include?(controller_path)
    return if @shop && (!@shop.approved? || @shop.on_hold?)
    query = request.query_parameters.except(*PublicSeoHelper::SEO_TRACKING_PARAMS)
    path = request.path + (query.empty? ? "" : "?#{query.to_query}")
    { url: request.base_url + path, title: @shop&.name || @article&.title || @page_title || "吸えログ",
      shop_id: @shop&.id, save_search: %w[home geographies shop_discovery].include?(controller_path) }
  end

  def public_event_tracking_enabled?
    !controller_path.start_with?("admin/") && AffiliateClicks::Traffic.eligible?(request, cookies)
  end
end
