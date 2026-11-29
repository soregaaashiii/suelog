module Areas
  class Bootstrap
    def self.call
      new.call
    end
    def call
      @nodes = AreaNode.all.index_by(&:key)
      groups = JSON.parse(Rails.root.join("config/areas/regions.json").read)
      civic = JSON.parse(Rails.root.join("config/areas/municipalities.json").read)
      @legacy = JSON.parse(Rails.root.join("config/areas/markets.json").read)
      @edges = []
      @created_ids = Set.new
      groups.each do |label, prefectures|
        region = node("region:#{label}", name: label, kind: "region")
        prefectures.each do |prefecture|
          pref = node("pref:#{prefecture}", name: prefecture, kind: "prefecture", aliases: [prefecture.sub(/[都府県]\z/, "")], context: { "prefecture" => prefecture })
          edge(region, pref)
          Array(civic[prefecture]).each do |municipality|
            local = node("municipality:#{prefecture}:#{municipality}", name: municipality, kind: "municipality", context: { "prefecture" => prefecture, "municipalities" => [municipality] })
            edge(pref, local)
            # City-wide search remains available without making users pass through it.
            city = municipality[/\A.+?市(?=.+区\z)/]
            if city
              city_node = node("city:#{prefecture}:#{city}", name: city, kind: "municipality", context: { "prefecture" => prefecture, "municipalities" => [city] })
              edge(pref, city_node)
              edge(city_node, local, navigation: false)
            end
          end
        end
      end
      pref = @legacy.fetch("legacy_prefecture")
      @legacy.fetch("markets").each do |market|
        major = node("market:#{market.fetch('key')}", name: market.fetch("name"), kind: "major", legacy_key: "market:#{market.fetch('key')}", priority: 100,
          aliases: ([market.fetch("key")] + market.fetch("aliases")), context: { "prefecture" => pref, "municipalities" => market.fetch("municipalities"), "station_aliases" => market.fetch("stations") })
        market.fetch("municipalities").each { |city| edge(@nodes["municipality:#{pref}:#{city}"], major) }
      end
      definitions = JSON.parse(Rails.root.join("config/seo/geographies.json").read)
      definitions.fetch("regions").each do |slug, data|
        record = @nodes["municipality:#{pref}:#{data.fetch('label')}"]
        record&.update!(legacy_key: "geo:region:#{slug}") if record&.legacy_key.blank?
      end
      definitions.fetch("stations").each do |slug, data|
        municipalities = data.fetch("regions").filter_map { |key| definitions.dig("regions", key, "label") }
        station = node("legacy-station:#{slug}", name: data.fetch("label"), kind: "station", legacy_key: "geo:station:#{slug}", aliases: data.fetch("aliases"),
          context: { "prefecture" => pref, "municipalities" => municipalities })
        markets = @legacy.fetch("markets").select { |m| (m.fetch("municipalities") & municipalities).any? && (m.fetch("stations").map { |s| normalize(s) } & data.fetch("aliases").map { |s| normalize(s) }).any? }
        municipalities.each { |city| edge(@nodes["municipality:#{pref}:#{city}"], station, navigation: markets.empty?) }
        markets.each { |market| edge(@nodes["market:#{market.fetch('key')}"], station) }
      end
      @edges.each_slice(1000) { |batch| AreaLink.insert_all(batch, unique_by: [:parent_id, :child_id]) }
      Graph.rebuild!
      Indexer.clear_cache!
    end
    def normalize(value) = ShopKeywordSearch.normalize(value).delete_suffix("駅")
    def node(key, **attributes)
      @nodes[key] ||= AreaNode.create!(key: key, **attributes).tap { |record| @created_ids.add(record.id) }
    end
    def edge(parent, child, navigation: true)
      @edges << { parent_id: parent.id, child_id: child.id, navigation: navigation } if parent && child && (@created_ids.include?(child.id) || @created_ids.include?(parent.id))
    end
  end
end
