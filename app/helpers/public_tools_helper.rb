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
    return false if controller_path.start_with?("admin/")
    reasons = AffiliateClicks::Traffic.reasons(request, cookies)
    # Turbo retrieves normal HTML with fetch (destination=empty). This is not
    # an affiliate redirect or an invalid user interaction. Explicit prefetch
    # and bot/admin reasons remain excluded.
    if request.get? && request.headers["Sec-Fetch-Dest"] == "empty" && request.headers["Accept"].to_s.include?("text/html")
      reasons -= [ "non_navigation" ]
    end
    reasons.empty?
  end
end
