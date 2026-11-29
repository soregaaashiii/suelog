module Genres
  class Indexer
    def self.clear_cache! = (@snapshot = nil)
    def self.snapshot
      @mutex ||= Mutex.new
      @mutex.synchronize do
        if @snapshot.nil? || @snapshot_at < 1.minute.ago
          @snapshot = { aliases: GenreAlias.pluck(:normalized, :genre_node_id).to_h, known: Inventory.known_names }
          @snapshot_at = Time.current
        end
        @snapshot
      end
    end
    def self.sync(shop)
      attempts = 0
      begin
        return unless GenreNode.table_exists? && GenreClosure.exists?
        new.sync_batch([shop])
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
        # Another registration may have created the same new alias meanwhile.
        attempts += 1
        clear_cache!
        retry if attempts < 2
        Rails.logger.error("[GenreIndex] shop=#{shop.id} #{e.class}; genres:refreshで再関連付けできます")
      rescue StandardError => e
        Rails.logger.error("[GenreIndex] shop=#{shop.id} #{e.class}; genres:refreshで再関連付けできます")
      end
    end
    def self.refresh!
      indexer = new
      Shop.select(:id, :genre, :genre_other).find_in_batches(batch_size: 500) { |shops| indexer.sync_batch(shops) }
      clear_cache!
    end
    def initialize
      data = self.class.snapshot
      @aliases = data.fetch(:aliases).dup
      @known = data.fetch(:known).dup | @aliases.keys.to_set
    end
    def names(shop)
      values = [shop.genre, shop.genre_other]
      values.shift if shop.genre == "その他" && shop.genre_other.present?
      result = values.flat_map { |value| Inventory.tokens(value, known: @known) }.uniq
      result.presence || ["その他"]
    end
    def resolve(name)
      key = GenreNode.normalize(name)
      return @aliases[key] if @aliases.key?(key)
      if @known.include?(key)
        Bootstrap.call(names: [name])
        found = GenreAlias.find_by!(normalized: key)
        return @aliases[key] = found.genre_node_id
      end
      # New unrecognized names are kept verbatim under Other, never inferred.
      GenreNode.transaction do
        existing = GenreAlias.find_by(normalized: key)
        return @aliases[key] = existing.genre_node_id if existing
        node = GenreNode.create_or_find_by!(key: "genre:#{key}") { |n| n.name = name; n.needs_review = true }
        alias_record = GenreAlias.create_or_find_by!(normalized: key) { |a| a.name = name; a.genre_node = node }
        parent = GenreNode.find_by!(key: "category:#{Inventory.config.fetch('fallback_category')}")
        Graph.attach(parent, node)
        node.refresh_search_text!
        @known.add(key)
        @aliases[key] = alias_record.genre_node_id
      end
    end
    def sync_batch(shops)
      rows = shops.flat_map { |shop| names(shop).map { |name| { shop_id: shop.id, genre_node_id: resolve(name), source: "automatic" } } }.uniq
      ShopGenreMembership.transaction do
        ShopGenreMembership.where(shop_id: shops.map(&:id), source: "automatic").delete_all
        rows.each_slice(1000) { |batch| ShopGenreMembership.insert_all(batch, unique_by: [:shop_id, :genre_node_id]) }
      end
    end
    def self.audit
      inventory = Inventory.report
      missing = []
      indexer = new
      Shop.select(:id, :genre, :genre_other).find_in_batches(batch_size: 500) do |shops|
        memberships = ShopGenreMembership.where(shop_id: shops.map(&:id)).pluck(:shop_id, :genre_node_id).group_by(&:first).transform_values { |rows| rows.map(&:last).to_set }
        aliases = snapshot.fetch(:aliases)
        missing.concat(shops.select { |shop| indexer.names(shop).any? { |name| id = aliases[GenreNode.normalize(name)]; id.nil? || !memberships.fetch(shop.id, Set.new).include?(id) } }.map(&:id))
      end
      registered = GenreAlias.pluck(:normalized, :genre_node_id).to_h
      covered = GenreClosure.where(ancestor_id: GenreNode.where(category: true).select(:id)).distinct.pluck(:descendant_id).to_set
      unmatched = inventory[:genres].reject { |row| covered.include?(registered[GenreNode.normalize(row[:original])]) }
      inventory.merge(dry_run: false, missing: unmatched.map { |r| r[:original] }, classified_count: inventory[:original_genre_count] - unmatched.size,
        classification_rate: inventory[:original_genre_count].zero? ? 100.0 : ((inventory[:original_genre_count] - unmatched.size) * 100.0 / inventory[:original_genre_count]).round(2),
        shops_with_memberships: ShopGenreMembership.distinct.count(:shop_id), missing_shop_ids: missing)
    end
  end
end
