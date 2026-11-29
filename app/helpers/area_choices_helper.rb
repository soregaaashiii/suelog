module AreaChoicesHelper
  def current_area_choice
    return @selected_search_area if @selected_search_area
    return AreaNode.active.find_by(id: params[:area_id])&.canonical if params[:area_id].present?
    if @geographic_page
      return AreaNode.active.find_by(legacy_key: "geo:#{@geographic_page.fetch('kind')}:#{@geographic_page.fetch('slug')}")
    end
    if @forced_station_label.present?
      matches = AreaNode.active.where(kind: "station").where("search_text LIKE ?", "%#{AreaNode.sanitize_sql_like(ShopKeywordSearch.normalize(@forced_station_label).delete_suffix('駅'))}%").limit(20)
      exact = matches.select { |node| ([node.name] + node.aliases).any? { |name| ShopKeywordSearch.normalize(name).delete_suffix("駅") == ShopKeywordSearch.normalize(@forced_station_label).delete_suffix("駅") } }
      return exact.first if exact.one?
    end
    AreaNode.active.find_by(legacy_key: "market:#{@current_area_key}") if @current_area_key.present?
  end
end
