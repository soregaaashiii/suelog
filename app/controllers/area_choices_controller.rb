class AreaChoicesController < ApplicationController
  def index
    response.headers["X-Robots-Tag"] = "noindex"
    entry = Rails.cache.fetch(cache_key, expires_in: 30.seconds) do
      payload = choices
      { payload: payload, expires_at: 30.seconds.from_now.to_f }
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
      ["browse", params[:parent].presence, params[:trail].to_s.split(",").map(&:to_i)]
    end
    "areas/choices/v1/#{Digest::SHA256.hexdigest([params[:registration] == "1", selection].to_json)}"
  end

  def choices
    if params[:q].present?
      { results: Areas::Catalog.search(params[:q], include_empty: params[:registration] == "1") }
    elsif params[:ids].present?
      ids = params[:ids].to_s.split(",").first(8).map(&:to_i)
      { results: Areas::Catalog.visible(AreaNode.active.where(id: ids), include_empty: params[:registration] == "1") }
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
      { current: node && Areas::Catalog.serialize(node, count: Areas::Catalog.counts([node.id])[node.id].to_i),
        breadcrumbs: path, children: Areas::Catalog.children(node, include_empty: params[:registration] == "1"), popular: node ? [] : Areas::Catalog.popular }
    end
  end
end
