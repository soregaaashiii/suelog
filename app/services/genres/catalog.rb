module Genres
  class Catalog
    def self.counts(ids)
      return {} if ids.empty?
      key = "genres/public-counts/v1/#{Digest::SHA256.hexdigest(ids.sort.join(','))}"
      ChoiceResponseCache.fragment(key) do
        ShopGenreMembership.joins(PublicShopIdQuery.join("shop_genre_memberships.shop_id"))
          .joins("INNER JOIN genre_closures ON genre_closures.descendant_id = shop_genre_memberships.genre_node_id")
          .where(genre_closures: { ancestor_id: ids }).group("genre_closures.ancestor_id").distinct.count(:shop_id)
      end
    end
    def self.serialize(node, count: nil)
      { id: node.id, name: node.name, label: node.name, registration_value: (Shop::GENRES.include?(Shop::GENRE_ALIASES[node.name] || node.name) ? (Shop::GENRE_ALIASES[node.name] || node.name) : "custom_genre:#{node.name}"), icon: node.icon, icon_key: (node.category? ? node.key.delete_prefix("category:") : nil), kind: node.category? ? "category" : "genre", count: count }
    end
    def self.visible(nodes, include_empty: false, numbers: nil)
      nodes = nodes.to_a
      numbers ||= counts(nodes.map(&:id))
      nodes.filter_map { |node| serialize(node, count: numbers[node.id]) if include_empty || numbers.fetch(node.id, 0).positive? }
    end
    def self.children(node, include_empty: false)
      browse(node, include_empty: include_empty).fetch(:children)
    end
    def self.browse(node, include_empty: false)
      scope = node ? GenreNode.where(id: GenreLink.where(parent_id: node.id).select(:child_id)) : GenreNode.where(category: true)
      nodes = scope.active.order(priority: :desc, name: :asc).to_a
      numbers = counts((nodes.map(&:id) + [ node&.id ]).compact.uniq)
      { current: node && serialize(node, count: numbers.fetch(node.id, 0)),
        children: visible(nodes, include_empty: include_empty, numbers: numbers) }
    end
    def self.breadcrumbs(node)
      path, visited = [], Set.new
      while node && !visited.include?(node.id)
        path.unshift(serialize(node)); visited.add(node.id)
        node = GenreNode.active.find_by(id: GenreLink.where(child_id: node.id).order(:id).pick(:parent_id))
      end
      path
    end
    def self.search(query, include_empty: false)
      raw = query.to_s.first(100)
      return [] if raw.blank?
      exact_id = GenreAlias.where(normalized: GenreNode.normalize(raw)).pick(:genre_node_id)
      known = exact_id ? Set[GenreNode.normalize(raw)] : Set.new
      terms = Inventory.tokens(raw, known: known).map { |term| GenreNode.normalize(term) }
      return [] if terms.empty? || terms.any?(&:blank?)
      terms = ([ GenreNode.normalize(raw) ] + terms).uniq
      conditions = terms.map { "genre_nodes.search_text LIKE ? ESCAPE '\\'" }.join(" OR ")
      scope = GenreNode.active.where(conditions, *terms.map { |term| "%#{GenreNode.sanitize_sql_like(term)}%" })
      visible(scope.order(priority: :desc, name: :asc), include_empty: include_empty).sort_by { |item| item[:id] == exact_id || GenreNode.normalize(item[:name]) == GenreNode.normalize(raw) ? 0 : 1 }.first(30)
    end
    def self.popular
      nodes = GenreNode.active.where(popular: true).order(priority: :desc, name: :asc)
      visible(nodes).sort_by { |row| -row[:count] }.first(6)
    end
  end
end
