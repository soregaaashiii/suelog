# frozen_string_literal: true

class ShopDiscoveryPages
  FILTERS = {
    "smoking/paper" => ["紙タバコが吸える店", "紙タバコのみ・紙と加熱式の両方に対応する登録条件のある店舗です。喫煙情報が未確認の店舗も含まれます。席や喫煙所、曜日・時間の制限は店舗詳細で確認してください。"],
    "equipment/private-room" => ["個室のある喫煙可能店舗", "半個室・完全個室の登録がある店舗です。個室内で吸えるとは限りません。対象の席を店舗詳細で確認してください。"],
    "equipment/private-room-izakaya" => ["個室のある喫煙可能な居酒屋", "半個室・完全個室のある居酒屋です。個室内の喫煙可否・人数・予約条件は各店舗で確認してください。"],
    "equipment/semi-private-room" => ["半個室のある喫煙可能店舗", "半個室と登録された店舗です。半個室内での喫煙可否は店舗ごとに確認してください。"],
    "equipment/all-you-can-drink" => ["飲み放題のある喫煙可能店舗", "飲み放題ありと登録された店舗です。対象コース・時間・料金は店舗詳細で確認してください。"],
    "hours/daytime" => ["昼営業の喫煙可能店舗", "通常営業時間の登録に11時〜15時の営業が含まれる店舗です。昼飲みやその時間帯の喫煙を保証するものではありません。"],
    "hours/late-night" => ["深夜営業の喫煙可能店舗", "登録された通常営業時間に午前0時〜5時の営業がある店舗です。深夜営業の曜日と、喫煙できる時間は各店舗で確認してください。"],
    "budget/under-3000" => ["予算3,000円以下の喫煙可能店舗", "登録された予算帯の上限が3,000円以下の店舗です。支払総額を保証するものではなく、注文内容や追加料金により変わります。"]
  }.freeze
  CACHE_KEY = "shop-discovery-pages/v3"

  def initialize(directory = GeographicDirectory.new)
    @directory = directory
  end

  def contexts
    @contexts ||= @directory.regions.map { |slug, data| ["/areas/#{slug}", data.except("ids").merge("slug" => slug)] }.to_h.merge(
      "/areas/osaka" => { "label" => "大阪府", "slug" => "osaka" },
      "/umeda" => { "label" => "梅田", "slug" => "umeda" },
      "/namba" => { "label" => "難波", "slug" => "namba" }).merge(
        @directory.stations.to_h { |slug, data| ["/stations/#{slug}", data.except("ids").merge("slug" => slug, "label" => "#{data.fetch('label')}周辺")] }
      ).tap do |contexts|
        facets = GeographicFacets.new(@directory)
        contexts.to_a.each do |base, context|
          next unless base.start_with?("/areas/", "/stations/")
          entry = @directory.definition(base.start_with?("/stations/") ? "station" : "region", context.fetch("slug"))
          next unless entry
          facets.definitions_for(entry).each do |facet|
            next unless facet["kind"] == "genre" && facets.stats(entry, facet).fetch("count").positive?
            contexts["#{base}/genre/#{facet.fetch('slug')}"] = context.merge("genre_label" => facet.fetch("label"), "genre_key" => "genre/#{facet.fetch('slug')}")
          end
        end
      end
  end

  def filter_allowed?(base, context, filter)
    return !context["genre_key"] && ShopDiscoveryConditions::CHAINS.key?(filter.delete_prefix("chain/")) if filter.start_with?("chain/")
    return false unless FILTERS.key?(filter)
    return false if context["genre_key"] && %w[smoking/paper equipment/private-room-izakaya].include?(filter)
    filter != "smoking/paper" || %w[/umeda /namba /areas/osaka].include?(base)
  end

  def build_definition(base, context, filter)
    if filter.start_with?("chain/")
      chain = ShopDiscoveryConditions::CHAINS.fetch(filter.delete_prefix("chain/"))
      { path: "#{base}/#{filter}", base: base, context: context, filter: filter, label: "#{context.fetch('label')}の喫煙可能な#{chain[:label]}", note: "登録店名からチェーンを識別しています。喫煙できる場所・たばこの種類・曜日・時間は店舗ごとに異なります。" }
    else
      label, note = FILTERS.fetch(filter)
      { path: "#{base}/#{filter}", base: base, context: context, filter: filter,
        label: "#{context.fetch('label')}の#{context['genre_label'] ? label.sub('喫煙可能店舗', '喫煙可能な' + context.fetch('genre_label')) : label}", note: note }
    end
  end

  def each_definition
    return enum_for(:each_definition) unless block_given?
    contexts.each do |base, context|
      (FILTERS.keys + ShopDiscoveryConditions::CHAINS.keys.map { |slug| "chain/#{slug}" }).each do |filter|
        yield build_definition(base, context, filter) if filter_allowed?(base, context, filter)
      end
    end
    ShopDiscoveryConditions::CHAINS.each do |slug, chain|
      yield({ path: "/chains/#{slug}", base: nil, context: { "label" => chain[:label] }, filter: "chain/#{slug}", label: "#{chain[:label]}の喫煙可能店舗", note: "吸えログに登録された店舗を掲載しています。チェーン全店が喫煙可能という意味ではありません。喫煙条件は店舗ごとに確認してください。" })
    end
  end

  def definitions
    @definitions ||= each_definition.select { |entry| existing_definition?(entry) || snapshot.key?(entry[:path]) }
  end

  def definition(path)
    found = (@definitions_by_path ||= definitions.index_by { |entry| entry[:path] })[path]
    return found if found
    match = path.to_s.match(%r{\A(.+)/(smoking|equipment|hours|budget|chain)/([a-z0-9-]+)\z})
    return unless match && (context = contexts[match[1]])
    filter = "#{match[2]}/#{match[3]}"
    build_definition(match[1], context, filter) if filter_allowed?(match[1], context, filter)
  end

  def context_paths(row)
    region = @directory.region_key(row[:address])
    @master_paths ||= begin
      index = Hash.new { |hash, key| hash[key] = [] }
      @directory.master_entries.each do |entry|
        entry.fetch("ids").each { |id| index[id] << @directory.path(entry) }
      end
      index
    end
    paths = @master_paths.fetch(row[:id], []).dup
    station = @directory.station_key(row[:nearest_station], region)
    paths << "/stations/#{station}" if station
    if region || row[:address].to_s.delete(" 　").start_with?("大阪府")
      paths << "/areas/osaka"
      paths << "/areas/#{region}" if region
      %w[umeda namba].each do |area|
        label = area == "umeda" ? "梅田" : "難波"
        paths << "/#{area}" if [row[:area], row[:address], row[:nearest_station]].any? { |v| v.to_s.include?(label) }
      end
    end
    unless row.key?(:seo_genre_keys)
      @master_genre_keys ||= begin
        index = Hash.new { |hash, id| hash[id] = [] }
        SeoGenreMaster.snapshot.each do |slug, genre|
          genre.fetch("ids").each { |id| index[id] << "genre/#{slug}" }
        end
        index
      end
      row = row.merge(seo_genre_keys: @master_genre_keys.fetch(row[:id], []))
    end
    genre_keys = GeographicFacets.keys_for(row).select { |key| key.match?(%r{\Agenre/[^/]+\z}) }
    bases = paths.uniq
    bases + bases.flat_map { |base| genre_keys.map { |key| "#{base}/#{key}" }.select { |path| contexts.key?(path) } }
  end

  def snapshot
    @snapshot ||= SeoSnapshot.fetch(:discovery) do
      result = each_definition.filter_map { |entry| [entry[:path], nil] if existing_definition?(entry) }.to_h
      @directory.source_rows.each do |row|
        id = row.fetch(:id)
        bases = context_paths(row)
        next if bases.empty?
        ShopDiscoveryConditions.keys(row).each do |key|
          bases.each do |base|
            path = "#{base}/#{key}"
            (result[path] ||= SeoIdSet.new) << id if (context = contexts[base]) && filter_allowed?(base, context, key)
          end
          if key.start_with?("chain/")
            path = "/chains/#{key.delete_prefix('chain/')}"
            (result[path] ||= SeoIdSet.new) << id
          end
        end
      end
      result.transform_values { |ids| ids ? ids.seal : SeoIdSet::EMPTY }
    end
  end

  def ids(entry) = snapshot.fetch(entry[:path], SeoIdSet::EMPTY)

  def scope(entry)
    # Recheck current conditions after the cached snapshot, including moderation.
    base = Shop.approved.where(id: ids(entry).to_a)
    current_ids = base.reorder(nil).pluck(:id, *ShopDiscoveryConditions::COLUMNS).filter_map do |id, *values|
      row = ShopDiscoveryConditions::COLUMNS.zip(values).to_h.merge(id: id)
      id if (entry[:base].nil? || context_paths(row).include?(entry[:base])) && ShopDiscoveryConditions.keys(row).include?(entry[:filter])
    end
    base.where(id: current_ids)
  end

  def decisions
    @decisions ||= SeoSnapshot.fetch(:discovery_decisions) do
      policy = SeoIndexPolicy.new
      seen = {}
      definitions.sort_by do |entry|
        [existing_definition?(entry) ? 0 : 1, entry[:base].nil? ? 0 : 1, entry[:path]]
      end.to_h do |entry|
        count = ids(entry).size
        canonical = entry[:path]
        reason = policy.reason(entry[:path], count: count, ids: ids(entry))
        published = policy.eligible?(entry[:path], count: count, ids: ids(entry))
        if published && !existing_definition?(entry) && (parent = parent_decision(entry))
          if parent[:count] - count < GeographicFacets::MIN_DIFFERENCE || count.fdiv(parent[:count]) > GeographicFacets::MAX_PARENT_SHARE
            canonical, published, reason = parent[:canonical], false, "near_parent"
          end
        end
        if published
          signature = SeoIdSet.fingerprint(ids(entry))
          if seen.key?(signature)
            canonical = seen.fetch(signature)
            published = false
            reason = "duplicate"
          else
            seen[signature] = canonical
            reason = "eligible"
          end
        end
        [entry[:path], { published: published, canonical: canonical, reason: reason }]
      end
    end
  end

  def existing_definition?(entry)
    !entry[:context]["genre_key"] && !entry[:base].to_s.start_with?("/stations/") &&
      !%w[equipment/semi-private-room equipment/all-you-can-drink hours/daytime].include?(entry[:filter])
  end

  def parent_decision(entry)
    return unless entry[:base]&.start_with?("/areas/", "/stations/")
    node = @directory.definition(entry[:base].start_with?("/stations/") ? "station" : "region", entry[:context].fetch("slug"))
    return unless node
    if entry[:context]["genre_key"]
      @facets ||= GeographicFacets.new(@directory)
      facet = @facets.definition("genre", entry[:context].fetch("genre_key").delete_prefix("genre/"))
      { count: @facets.stats(node, facet).fetch("count"), canonical: @facets.decision(node, facet).fetch(:canonical) }
    else
      { count: @directory.stats(node).fetch("count"), canonical: @directory.canonical_path(node) }
    end
  end

  def decision(entry) = decisions.fetch(entry[:path])

  def published
    definitions.select { |entry| decision(entry)[:published] }
  end

  def metadata(entry)
    { heading: entry[:label], title: "#{entry[:label]}｜吸えログ", description: "#{entry[:label]}を掲載。営業時間・地図・喫煙条件を比較できます。#{entry[:note]}" }
  end

  def rows
    definitions.map do |entry|
      count = ids(entry).size
      state = decision(entry)
      { label: entry[:label], kind: entry[:filter].split('/').first, geography_kind: "discovery", count: count, parent_count: count,
        path: entry[:path], url: PublicSitemap::HOST + entry[:path], canonical: count.zero? ? nil : PublicSitemap::HOST + state[:canonical],
        status: count.zero? ? "not_found" : (state[:published] ? "index" : "noindex"),
        reason: state[:reason] }
    end
  end
end
