class SavedShopsController < ApplicationController
  before_action do
    @seo_noindex = true
    response.headers["X-Robots-Tag"] = "noindex, follow"
    response.headers["Cache-Control"] = "private, no-store"
  end

  def index; end

  def shops
    ids = params[:ids]
    return head :bad_request unless ids.is_a?(Array) && ids.size <= 50 && ids.all? { |id| id.to_s.match?(/\A[1-9][0-9]{0,11}\z/) }
    ids = ids.map(&:to_i).uniq
    records = Shop.approved.where(id: ids).select(*Shop.public_display_columns).index_by(&:id)
    @shops = ids.filter_map { |id| records[id] }
    render partial: "saved_shops/list", formats: [ :html ], content_type: "text/html", locals: { shops: @shops }
  end
end
