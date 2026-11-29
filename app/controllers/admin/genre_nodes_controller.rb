class Admin::GenreNodesController < Admin::BaseController
  def index
    response.headers["Cache-Control"] = "no-store"
    scope = GenreNode.order(category: :desc, priority: :desc, name: :asc)
    scope = scope.where("search_text LIKE ?", "%#{GenreNode.sanitize_sql_like(GenreNode.normalize(params[:q]))}%") if params[:q].present?
    scope = scope.where(needs_review: true) if params[:review].present?
    if params[:other].present?
      parent = GenreNode.find_by(key: "category:#{Genres::Inventory.config.fetch('fallback_category')}")
      scope = scope.where(id: GenreClosure.where(ancestor_id: parent&.id).select(:descendant_id))
    end
    if request.format.json?
      render json: scope.limit(30).map { |node| { id: node.id, label: node.name } }
    else
      @nodes = scope.page(params[:page]).per(50)
      @counts = Genres::Catalog.counts(@nodes.map(&:id))
      @total_counts = ShopGenreMembership.joins("INNER JOIN genre_closures ON genre_closures.descendant_id = shop_genre_memberships.genre_node_id")
        .where(genre_closures: { ancestor_id: @nodes.map(&:id) }).group("genre_closures.ancestor_id").distinct.count(:shop_id)
    end
  end
  def audit
    response.headers["Cache-Control"] = "no-store"
    report = params[:dry_run].present? ? Genres::Inventory.report : Genres::Indexer.audit
    nodes = GenreNode.includes(:parents, :genre_aliases).order(category: :desc, name: :asc)
    parent = GenreNode.find_by(key: "category:#{Genres::Inventory.config.fetch('fallback_category')}")
    other_ids = GenreClosure.where(ancestor_id: parent&.id).pluck(:descendant_id).to_set
    render json: report.merge(taxonomy: nodes.map { |node| { id: node.id, name: node.name, category: node.category, parents: node.parents.map(&:name), aliases: node.genre_aliases.map(&:name),
      other: other_ids.include?(node.id), needs_review: node.needs_review, active: node.active } })
  end
  def new
    @node = GenreNode.new(active: true)
  end
  def edit
    @node = GenreNode.find(params[:id])
  end
  def create
    @node = GenreNode.new(key: "manual:#{SecureRandom.uuid}")
    save_node
  end
  def update
    @node = GenreNode.find(params[:id])
    save_node
  end
  private
  def save_node
    data = params.require(:genre_node).permit(:name, :category, :icon, :active, :popular, :needs_review, :priority, :aliases_text, parent_ids: [])
    GenreNode.transaction do
      old_name = @node.name
      aliases = data[:aliases_text].to_s.lines.map(&:strip).reject(&:blank?) | [data[:name].to_s.strip, old_name].compact.reject(&:blank?)
      desired = aliases.map { |name| GenreNode.normalize(name) }.uniq
      known = Genres::Inventory.known_names
      used = Genres::Inventory.raw_values.flat_map { |name| Genres::Inventory.tokens(name, known: known) }.map { |name| GenreNode.normalize(name) }.to_set
      removed = @node.persisted? ? @node.genre_aliases.where.not(normalized: desired) : GenreAlias.none
      raise ArgumentError, "登録情報で使用中の別名は削除できません" if removed.any? { |row| used.include?(row.normalized) }
      @node.assign_attributes(data.slice(:name, :category, :icon, :active, :popular, :needs_review, :priority))
      @node.save!
      removed.delete_all
      aliases.each { |name| @node.genre_aliases.find_or_create_by!(normalized: GenreNode.normalize(name)) { |row| row.name = name } }
      if !@node.category? && Array(data[:parent_ids]).reject(&:blank?).empty?
        raise ArgumentError, "通常のジャンルには所属カテゴリを指定してください"
      end
      @node.parent_links.delete_all
      Array(data[:parent_ids]).reject(&:blank?).map(&:to_i).uniq.each { |id| GenreLink.create!(parent: GenreNode.find(id), child: @node) }
      Genres::Graph.rebuild!
      @node.refresh_search_text!
    end
    Genres::Indexer.clear_cache!
    Genres::Indexer.refresh!
    redirect_to edit_admin_genre_node_path(@node), flash: { admin_notice: "ジャンルを保存しました。元の店舗情報は変更せず検索用の所属を更新しました。" }
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, ArgumentError => e
    @node.errors.add(:base, e.message)
    render @node.persisted? ? :edit : :new, status: :unprocessable_entity
  end
end
