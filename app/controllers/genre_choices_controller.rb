class GenreChoicesController < ApplicationController
  def index
    response.headers["Cache-Control"] = "private, max-age=30"
    response.headers["X-Robots-Tag"] = "noindex"
    if params[:q].present?
      render json: { results: Genres::Catalog.search(params[:q]) }
    elsif params[:ids].present?
      render json: { results: Genres::Catalog.visible(GenreNode.active.where(id: params[:ids].to_s.split(",").first(8).map(&:to_i))) }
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
      render json: { current: node && Genres::Catalog.serialize(node, count: Genres::Catalog.counts([node.id])[node.id].to_i), breadcrumbs: path,
        children: Genres::Catalog.children(node), popular: node ? [] : Genres::Catalog.popular }
    end
  end
end
