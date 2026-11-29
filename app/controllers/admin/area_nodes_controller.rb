class Admin::AreaNodesController < Admin::BaseController
  def index
    scope = AreaNode.order(:kind, :name)
    scope = scope.where("search_text LIKE ?", "%#{AreaNode.sanitize_sql_like(ShopKeywordSearch.normalize(params[:q]))}%") if params[:q].present?
    if request.format.json?
      render json: scope.limit(30).map { |node| { id: node.id, label: node.label } }
    else
      @nodes = scope.page(params[:page]).per(50)
    end
  end
  def new
    @node = AreaNode.new(kind: "major", active: true, aliases: [], context: {})
  end
  def edit
    @node = AreaNode.find(params[:id])
  end
  def create
    @node = AreaNode.new(key: "manual:#{SecureRandom.uuid}")
    save_node
  end
  def update
    @node = AreaNode.find(params[:id])
    save_node
  end
  private
  def save_node
    data = params.require(:area_node).permit(:name, :kind, :active, :priority, :aliases_text, :prefecture, :municipalities_text, :station_aliases_text, :manual_shop_ids, parent_ids: [])
    AreaNode.transaction do
      @node.assign_attributes(data.slice(:name, :kind, :active, :priority))
      @node.aliases = lines(data[:aliases_text])
      @node.context = { "prefecture" => data[:prefecture].to_s.strip, "municipalities" => lines(data[:municipalities_text]), "station_aliases" => lines(data[:station_aliases_text]) }
      @node.save!
      @reindex = @node.saved_changes.keys.intersect?(%w[context aliases kind])
      @node.parent_links.delete_all
      Array(data[:parent_ids]).reject(&:blank?).map(&:to_i).uniq.each do |id|
        AreaLink.create!(parent: AreaNode.find(id), child: @node)
      end
      Areas::Graph.rebuild!
      if data.key?(:manual_shop_ids)
        ids = data[:manual_shop_ids].to_s.split(/[\s,、]+/).reject(&:blank?).map { |id| Integer(id) }.uniq
        raise ArgumentError, "存在しない店舗IDが含まれています" unless Shop.where(id: ids).count == ids.length
        @node.shop_area_memberships.where(source: "manual").where.not(shop_id: ids).delete_all
        rows = ids.map { |id| { area_node_id: @node.id, shop_id: id, source: "manual" } }
        ShopAreaMembership.upsert_all(rows, unique_by: [:shop_id, :area_node_id], update_only: [:source]) if rows.any?
      end
    end
    Areas::Indexer.clear_cache!
    Areas::Indexer.refresh! if @reindex
    redirect_to edit_admin_area_node_path(@node), flash: { admin_notice: "エリアを保存しました。公開店舗のあるエリアだけ選択画面に表示されます。" }
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, ArgumentError => e
    @node.errors.add(:base, e.message)
    render @node.persisted? ? :edit : :new, status: :unprocessable_entity
  end
  def lines(value) = value.to_s.split(/[\n,、]+/).map(&:strip).reject(&:blank?).uniq
end
