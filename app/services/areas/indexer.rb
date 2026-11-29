module Areas
  class Indexer
    def self.sync(shop)
      return unless AreaNode.table_exists? && AreaClosure.exists?
      new(catalog: snapshot).sync(shop)
    rescue StandardError => e
      Rails.logger.warn("[AreaIndex] shop=#{shop.id} #{e.class}; areas:refreshで再分類できます")
    end

    def self.snapshot
      @mutex ||= Mutex.new
      @mutex.synchronize do
        if @snapshot.nil? || @snapshot_at < 1.minute.ago
          @snapshot, @snapshot_at = AreaNode.all.to_a, Time.current
        end
        @snapshot
      end
    end
    def self.clear_cache! = (@snapshot = nil)

    def self.refresh!
      indexer = new(catalog: AreaNode.all.to_a)
      Shop.select(:id, :address, :nearest_station, :area, :approved, :on_hold, :hold_reason).find_in_batches(batch_size: 500) { |shops| indexer.sync_batch(shops) }
      clear_cache!
    end

    def initialize(catalog:)
      @nodes = catalog
      @prefecture_nodes = catalog.select { |n| n.kind == "prefecture" }
      @prefectures = @prefecture_nodes.map { |n| n.context["prefecture"].presence || n.name }.uniq
      civic = catalog.select { |n| n.kind == "municipality" }
      @civic_pairs = civic.group_by { |n| n.context["prefecture"] }.transform_values { |nodes| nodes.flat_map { |node| Array(node.context["municipalities"]).map { |name| [node, name] } } }
      @civic_by_initial = @civic_pairs.values.flatten(1).group_by { |_node, name| name[0] }
      @markets = catalog.select { |n| %w[major detail].include?(n.kind) }
      @local_station_index = Hash.new { |h, k| h[k] = [] }
      @station_index = Hash.new { |h, k| h[k] = [] }
      catalog.select { |n| n.kind == "station" && !n.context["merged_into"] }.each { |n| register_station(n) }
    end

    def compact(value) = value.to_s.unicode_normalize(:nfkc).delete(" 　")
    def station_key(value) = ShopKeywordSearch.normalize(value).delete_suffix("駅")
    def register_station(node)
      Array(node.context["municipalities"]).each do |city|
        @local_station_index[[node.context["prefecture"], StationName.locality(city)]] |= [node]
      end
      ([node.name] + node.aliases).each { |name| @station_index[[node.context["prefecture"], station_key(name)]] |= [node] }
    end

    def address_node(address)
      value = compact(address).sub(/\A(?:日本[、,]*)?(?:〒?\d{3}[-ー]?\d{4}[、,]*)?/, "")
      prefecture = @prefectures.find { |name| value.start_with?(name) }
      text = prefecture ? value.delete_prefix(prefecture) : value
      pairs = prefecture ? @civic_pairs.fetch(prefecture, []) : @civic_by_initial.fetch(text[0], [])
      matching = pairs.select { |_node, name| text.start_with?(name) }
      longest = matching.map { |_node, name| name.length }.max
      finalists = matching.select { |_node, name| name.length == longest }
      finalists.one? ? finalists.first : nil
    end

    def station_name(raw) = StationName.extract(raw)

    def memberships(shop)
      return [] unless (shop.approved? && !shop.on_hold?) || shop.confirmed_non_smoking?
      civic, municipality = address_node(shop.address)
      unless civic
        address = compact(shop.address).sub(/\A(?:日本[、,]*)?(?:〒?\d{3}[-ー]?\d{4}[、,]*)?/, "")
        known = @prefecture_nodes.find { |node| node.context["prefecture"].present? && address.start_with?(node.context["prefecture"]) }
        return known ? [known.id] : []
      end
      pref = civic.context["prefecture"]
      station = station_name(shop.nearest_station)
      if !station && shop.nearest_station.present?
        # Recover a known terminal station from noisy text, never create one from it.
        ending = StationName.ending(shop.nearest_station)
        candidates = @local_station_index[[pref, StationName.locality(municipality)]].select do |node|
          node.context["prefecture"] == pref && Array(node.context["municipalities"]).any? { |city| StationName.locality(city) == StationName.locality(municipality) } &&
            StationName.extract(node.name) && ending.end_with?(node.name)
        end
        longest = candidates.map { |node| node.name.length }.max
        finalists = candidates.select { |node| node.name.length == longest }
        station = finalists.first.name if finalists.one?
      end
      markets = @markets.select do |node|
        node.context["prefecture"] == pref && Array(node.context["municipalities"]).include?(municipality) &&
          (([node.name] + node.aliases).any? { |name| compact(name) == compact(shop.area) && shop.area.present? } ||
           (station && Array(node.context["station_aliases"]).any? { |name| station_key(name) == station_key(station) }))
      end
      ids = [civic.id, *markets.map(&:id)]
      if station
        matches = @station_index[[pref, station_key(station)]].select { |node| Array(node.context["municipalities"]).any? { |city| StationName.locality(city) == StationName.locality(municipality) } }
        if matches.empty?
          key = "station:#{Digest::SHA256.hexdigest([pref, StationName.locality(municipality), station_key(station)].join('/')).first(24)}"
          node = AreaNode.find_by(key: key) || AreaNode.create_or_find_by!(key: key) do |row|
            row.name, row.kind, row.aliases = station, "station", [station]
            row.context = { "prefecture" => pref, "municipalities" => [municipality] }
          end
          Graph.attach(civic, node, navigation: markets.empty?)
          markets.each { |market| Graph.attach(market, node) }
          register_station(node)
          self.class.clear_cache!
          ids << node.id
        elsif matches.one?
          node = matches.first
          unless Array(node.context["municipalities"]).include?(municipality)
            node.update!(context: node.context.merge("municipalities" => (Array(node.context["municipalities"]) + [municipality]).uniq))
            Graph.attach(civic, node, navigation: markets.empty?)
            markets.each { |market| Graph.attach(market, node) }
          end
          ids << node.id
        end
      end
      ids.uniq
    end

    def sync(shop)
      rows = memberships(shop).map { |id| { shop_id: shop.id, area_node_id: id, source: "automatic" } }
      ShopAreaMembership.transaction do
        ShopAreaMembership.where(shop_id: shop.id, source: "automatic").delete_all
        ShopAreaMembership.insert_all(rows, unique_by: [:shop_id, :area_node_id]) if rows.any?
      end
    end

    def sync_batch(shops)
      rows = shops.flat_map { |shop| memberships(shop).map { |id| { shop_id: shop.id, area_node_id: id, source: "automatic" } } }
      ShopAreaMembership.transaction do
        ShopAreaMembership.where(shop_id: shops.map(&:id), source: "automatic").delete_all
        rows.each_slice(1000) { |batch| ShopAreaMembership.insert_all(batch, unique_by: [:shop_id, :area_node_id]) }
      end
    end
  end
end
