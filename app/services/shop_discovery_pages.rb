# frozen_string_literal: true

class ShopDiscoveryPages
  FILTERS = {
    "smoking/paper" => ["紙タバコが吸える店", "紙タバコのみ・紙と加熱式の両方に対応する登録条件のある店舗です。喫煙情報が未確認の店舗も含まれます。席や喫煙所、曜日・時間の制限は店舗詳細で確認してください。"],
    "equipment/private-room" => ["個室のある喫煙可能店舗", "半個室・完全個室の登録がある店舗です。個室内で吸えるとは限りません。対象の席を店舗詳細で確認してください。"],
    "equipment/private-room-izakaya" => ["個室のある喫煙可能な居酒屋", "半個室・完全個室のある居酒屋です。個室内の喫煙可否・人数・予約条件は各店舗で確認してください。"],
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
      "/namba" => { "label" => "難波", "slug" => "namba" })
  end

  def definitions
    @definitions ||= contexts.flat_map do |base, context|
      FILTERS.filter_map do |filter, (label, note)|
        next if filter == "smoking/paper" && !%w[/umeda /namba /areas/osaka].include?(base)
        { path: "#{base}/#{filter}", base: base, context: context, filter: filter, label: "#{context.fetch('label')}の#{label}", note: note }
      end + ShopDiscoveryConditions::CHAINS.map do |slug, chain|
        { path: "#{base}/chain/#{slug}", base: base, context: context, filter: "chain/#{slug}", label: "#{context.fetch('label')}の喫煙可能な#{chain[:label]}", note: "登録店名からチェーンを識別しています。喫煙できる場所・たばこの種類・曜日・時間は店舗ごとに異なります。" }
      end
    end + ShopDiscoveryConditions::CHAINS.map do |slug, chain|
      { path: "/chains/#{slug}", base: nil, context: { "label" => chain[:label] }, filter: "chain/#{slug}", label: "#{chain[:label]}の喫煙可能店舗", note: "吸えログに登録された店舗を掲載しています。チェーン全店が喫煙可能という意味ではありません。喫煙条件は店舗ごとに確認してください。" }
    end
  end

  def definition(path) = definitions.find { |entry| entry[:path] == path }

  def context_paths(row)
    region = @directory.region_key(row[:address])
    @master_paths ||= begin
      index = Hash.new { |hash, key| hash[key] = [] }
      @directory.master_entries.select { |entry| entry["kind"] == "region" }.each do |entry|
        entry.fetch("ids").each { |id| index[id] << @directory.path(entry) }
      end
      index
    end
    paths = @master_paths.fetch(row[:id], []).dup
    return paths unless region || row[:address].to_s.delete(" 　").start_with?("大阪府")
    paths << "/areas/osaka"
    paths << "/areas/#{region}" if region
    %w[umeda namba].each do |area|
      label = area == "umeda" ? "梅田" : "難波"
      paths << "/#{area}" if [row[:area], row[:address], row[:nearest_station]].any? { |v| v.to_s.include?(label) }
    end
    paths
  end

  def snapshot
    @snapshot ||= Rails.cache.fetch([CACHE_KEY, Digest::SHA256.hexdigest(definitions.to_json)], expires_in: 5.minutes) do
      result = definitions.to_h { |entry| [entry[:path], []] }
      @directory.source_rows.each do |row|
        id = row.fetch(:id)
        bases = context_paths(row)
        next if bases.empty?
        ShopDiscoveryConditions.keys(row).each do |key|
          bases.each { |base| result["#{base}/#{key}"]&.push(id) }
          result.fetch("/chains/#{key.delete_prefix('chain/')}") << id if key.start_with?("chain/")
        end
      end
      result
    end
  end

  def ids(entry) = snapshot.fetch(entry[:path])

  def scope(entry)
    # Recheck current conditions after the cached snapshot, including moderation.
    base = Shop.approved.where(id: ids(entry))
    current_ids = base.reorder(nil).pluck(:id, *ShopDiscoveryConditions::COLUMNS).filter_map do |id, *values|
      row = ShopDiscoveryConditions::COLUMNS.zip(values).to_h.merge(id: id)
      id if (entry[:base].nil? || context_paths(row).include?(entry[:base])) && ShopDiscoveryConditions.keys(row).include?(entry[:filter])
    end
    base.where(id: current_ids)
  end

  def decisions
    @decisions ||= begin
      seen = {}
      definitions.sort_by { |entry| [entry[:base].nil? ? 0 : 1, entry[:path]] }.to_h do |entry|
        count = ids(entry).size
        canonical = entry[:path]
        reason = count.zero? ? "no_shops" : "insufficient_shops"
        published = count >= GeographicDirectory::MIN_SHOPS
        if published
          signature = Digest::SHA256.hexdigest(ids(entry).sort.join(","))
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
