module Areas
  class Catalog
    def self.counts(ids)
      return {} if ids.empty?
      ShopAreaMembership.joins(:shop).merge(Shop.public_listing)
        .joins("INNER JOIN area_closures ON area_closures.descendant_id = shop_area_memberships.area_node_id")
        .where(area_closures: { ancestor_id: ids }).group("area_closures.ancestor_id").distinct.count(:shop_id)
    end
    def self.visible(nodes, include_empty: false)
      nodes = nodes.to_a.map(&:canonical).uniq(&:id)
      counts = counts(nodes.map(&:id))
      nodes.select { |node| include_empty || counts.fetch(node.id, 0).positive? }.map { |node| serialize(node, count: counts[node.id]) }
    end
    def self.serialize(node, count: nil)
      node = node.canonical
      { id: node.id, name: node.name, label: node.label, kind: node.kind, count: count, priority: node.priority }
    end
    def self.children(node, include_empty: false)
      node = node&.canonical
      ids = node ? AreaLink.where(parent_id: node.id, navigation: true).select(:child_id) : AreaNode.where.not(id: AreaLink.select(:child_id)).select(:id)
      visible(AreaNode.active.where(id: ids).order(priority: :desc, name: :asc), include_empty: include_empty)
    end
    def self.breadcrumbs(node)
      node = node&.canonical
      path, visited = [], Set.new
      while node && !visited.include?(node.id)
        path.unshift(serialize(node))
        visited.add(node.id)
        parent_id = AreaLink.where(child_id: node.id, navigation: true).order(:id).pick(:parent_id)
        node = AreaNode.active.find_by(id: parent_id)
      end
      path
    end
    def self.ranked(scope, limit:, exact: nil)
      exact_order = if exact.present?
        raw = exact.to_s.unicode_normalize(:nfkc).strip
        name = AreaNode.connection.quote(raw)
        station = AreaNode.connection.quote("#{raw}駅")
        alias_pattern = AreaNode.connection.quote("%\"#{AreaNode.sanitize_sql_like(raw)}\"%")
        "CASE WHEN area_nodes.name IN (#{name}, #{station}) OR area_nodes.aliases LIKE #{alias_pattern} ESCAPE '\\' THEN 0 ELSE 1 END, "
      else
        ""
      end
      scope.where("COALESCE(area_nodes.context, '') NOT LIKE ?", '%"merged_into"%').joins("INNER JOIN area_closures ON area_closures.ancestor_id = area_nodes.id")
        .joins("INNER JOIN shop_area_memberships ON shop_area_memberships.area_node_id = area_closures.descendant_id")
        .joins("INNER JOIN shops ON shops.id = shop_area_memberships.shop_id").merge(Shop.public_listing)
        .select("area_nodes.*, COUNT(DISTINCT shops.id) AS available_count").group("area_nodes.id")
        .order(Arel.sql("#{exact_order}area_nodes.priority DESC, COUNT(DISTINCT shops.id) DESC, area_nodes.name ASC")).limit(limit)
        .map { |node| serialize(node, count: node[:available_count].to_i) }
    end
    def self.popular
      ranked(AreaNode.active.where(kind: %w[major station]), limit: 6)
    end
    def self.search(query, include_empty: false)
      terms = ShopKeywordSearch.tokens(query.to_s.first(100))
      return [] if terms.empty? || terms.any?(&:blank?)
      scope = AreaNode.active
      terms.each { |term| scope = scope.where("area_nodes.search_text LIKE ? ESCAPE '\\'", "%#{AreaNode.sanitize_sql_like(term)}%") }
      if include_empty
        nodes = scope.where("COALESCE(area_nodes.context, '') NOT LIKE ?", '%"merged_into"%').order(priority: :desc, name: :asc).limit(30)
        visible(nodes, include_empty: true)
      else
        ranked(scope, limit: 30, exact: query)
      end
    end
  end
end
