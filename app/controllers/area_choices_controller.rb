class AreaChoicesController < ApplicationController
  def index
    response.headers["Cache-Control"] = "private, max-age=30"
    response.headers["X-Robots-Tag"] = "noindex"
    if params[:q].present?
      render json: { results: Areas::Catalog.search(params[:q]) }
    elsif params[:ids].present?
      ids = params[:ids].to_s.split(",").first(8).map(&:to_i)
      render json: { results: Areas::Catalog.visible(AreaNode.active.where(id: ids)) }
    else
      node = AreaNode.active.find(params[:parent]) if params[:parent].present?
      path = node ? Areas::Catalog.breadcrumbs(node) : []
      trail = params[:trail].to_s.split(",").map(&:to_i)
      if node && trail.any? && trail.uniq == trail
        chain = trail + [node.id]
        active = AreaNode.active.where(id: trail).index_by(&:id)
        valid = trail.all? { |id| active.key?(id) } && chain.each_cons(2).all? { |a, b| AreaLink.exists?(parent_id: a, child_id: b, navigation: true) }
        path = trail.map { |id| Areas::Catalog.serialize(active.fetch(id)) } + [Areas::Catalog.serialize(node)] if valid
      end
      render json: { current: node && Areas::Catalog.serialize(node, count: Areas::Catalog.counts([node.id])[node.id].to_i),
        breadcrumbs: path, children: Areas::Catalog.children(node), popular: node ? [] : Areas::Catalog.popular }
    end
  end
end
