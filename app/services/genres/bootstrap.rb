module Genres
  class Bootstrap
    def self.call(names: nil)
      attempts = 0
      begin
        GenreNode.transaction { new.call(names: names) }
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
        attempts += 1
        Indexer.clear_cache!
        retry if attempts < 2
        raise
      end
    end
    def call(names: nil)
      @config = Inventory.config
      @nodes = GenreNode.all.index_by(&:key)
      @aliases = GenreAlias.all.index_by(&:normalized)
      @created = Set.new
      @rules = @config.fetch("genres").index_by { |r| r.fetch("name") }
      @rules_by_alias = @rules.values.each_with_object({}) { |r, h| [r.fetch("name"), *r.fetch("aliases", [])].each { |n| h[GenreNode.normalize(n)] = r } }
      @categories = @config.fetch("categories").each_with_index.to_h do |row, index|
        n = node("category:#{row.fetch('key')}", name: row.fetch("name"), category: true, icon: row.fetch("icon"), priority: (12 - index) * 10)
        [n.name, *row.fetch("aliases", [])].each { |name| add_alias(n, name) }
        [row.fetch("key"), n]
      end
      (names || Inventory.report.fetch(:genres).map { |entry| entry.fetch(:original) }).each { |name| ensure_genre(name) }
      Graph.rebuild!
      @nodes.values.each(&:refresh_search_text!)
      Indexer.clear_cache!
    end
    def ensure_genre(name)
      normalized = GenreNode.normalize(name)
      if @aliases[normalized]
        existing = GenreNode.find(@aliases.fetch(normalized).genre_node_id)
        # Attach configured category cross-links only when the endpoint is newly created.
        apply_rule(existing, @rules_by_alias[normalized]) if @created.include?(existing.id)
        return existing
      end
      rule = @rules_by_alias[normalized]
      if rule
        category = @categories.values.find { |n| n.name == rule.fetch("name") }
        n = category || node("genre:#{GenreNode.normalize(rule.fetch('name'))}", name: rule.fetch("name"), popular: rule.fetch("popular", false))
        [rule.fetch("name"), *rule.fetch("aliases", [])].each { |alias_name| add_alias(n, alias_name) }
        apply_rule(n, rule)
      else
        n = node("genre:#{normalized}", name: name, needs_review: true)
        add_alias(n, name)
        attach(@categories.fetch(@config.fetch("fallback_category")), n)
      end
      n
    end
    def apply_rule(node, rule)
      return unless rule
      if rule["detail_parent"]
        attach(ensure_genre(rule.fetch("detail_parent")), node)
      else
        rule.fetch("parents").each { |parent| attach(@categories.fetch(parent), node) }
      end
    end
    def node(key, **attrs)
      @nodes[key] ||= GenreNode.create!(key: key, **attrs).tap { |n| @created.add(n.id) }
    end
    def add_alias(node, name)
      normalized = GenreNode.normalize(name)
      @aliases[normalized] ||= GenreAlias.create!(genre_node: node, name: name)
    end
    def attach(parent, child)
      return if parent.id == child.id
      GenreLink.find_or_create_by!(parent: parent, child: child) if @created.include?(parent.id) || @created.include?(child.id)
    end
  end
end
