class GenreChoicesController < ApplicationController
  def index
    response.headers["X-Robots-Tag"] = "noindex"
    entry = Rails.cache.fetch(cache_key, expires_in: 30.seconds) do
      { payload: choices, expires_at: 30.seconds.from_now.to_f }
    end
    remaining = [(entry.fetch(:expires_at) - Time.current.to_f).floor, 0].max
    response.headers["Cache-Control"] = "private, max-age=#{remaining}"
    render json: entry.fetch(:payload)
  end

  private

  def cache_key
    selection = if params[:q].present?
      ["search", params[:q].to_s.first(100)]
    elsif params[:ids].present?
      ["recent", params[:ids].to_s.split(",").first(8).map(&:to_i).uniq.sort]
    else
      ["browse", params[:parent].presence, params[:trail].to_s.split(",").first(3).map(&:to_i)]
    end
    "genres/choices/v1/#{Digest::SHA256.hexdigest([params[:registration] == "1", selection].to_json)}"
  end

  def choices
    if params[:q].present?
      { results: Genres::Catalog.search(params[:q], include_empty: params[:registration] == "1") }
    elsif params[:ids].present?
      { results: Genres::Catalog.visible(GenreNode.active.where(id: params[:ids].to_s.split(",").first(8).map(&:to_i)), include_empty: params[:registration] == "1") }
    else
      node = GenreNode.active.find(params[:parent]) if params[:parent].present?
      path = node ? Genres::Catalog.breadcrumbs(node) : []
      trail = params[:trail].to_s.split(",").first(3).map(&:to_i)
      if node && trail.any? && trail.uniq == trail
        chain = trail + [node.id]
        active = GenreNode.active.where(id: trail).index_by(&:id)
        if trail.all? { |id| active.key?(id) } && chain.each_cons(2).all? { |a, b| GenreLink.exists?(parent_id: a, child_id: b) }
          path = trail.map { |id| Genres::Catalog.serialize(active.fetch(id)) } + [Genres::Catalog.serialize(node)]
        end
      end
      { current: node && Genres::Catalog.serialize(node, count: Genres::Catalog.counts([node.id])[node.id].to_i), breadcrumbs: path,
        children: Genres::Catalog.children(node, include_empty: params[:registration] == "1"), popular: node ? [] : Genres::Catalog.popular }
    end
  end
end
