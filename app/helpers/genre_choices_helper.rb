module GenreChoicesHelper
  def current_genre_choice
    return @selected_search_genre if @selected_search_genre
    return GenreNode.active.find_by(id: params[:genre_id]) if params[:genre_id].present?
    name = params[:genre].presence || @forced_genre_label
    return if name.blank?
    canonical = HomeController::AREA_GENRE_MAP.dig(name, :label) || Shop::GENRE_ALIASES[name] || name
    alias_record = GenreAlias.find_by(normalized: GenreNode.normalize(canonical))
    alias_record&.genre_node if alias_record&.genre_node&.active?
  end
end
