# frozen_string_literal: true

class GeographicDirectory
  include Rails.application.routes.url_helpers

  CONFIG_TEXT = Rails.root.join("config/seo/geographies.json").read.freeze
  CONFIG = JSON.parse(CONFIG_TEXT).freeze
  MIN_SHOPS = 10 # Editorial publication threshold, not a search-engine requirement.
  CACHE_KEY = "geographic-directory/v8/#{Digest::SHA256.hexdigest(CONFIG_TEXT)}"
  ADDRESS_SQL = "REPLACE(REPLACE(COALESCE(shops.address, ''), ' ', ''), '　', '')".freeze

  def master_entries = @master_entries ||= SeoAreaMaster.snapshot
  def regions = @regions ||= CONFIG.fetch("regions").merge(master_entries.select { |entry| entry["kind"] == "region" }.index_by { |entry| entry.fetch("slug") })
  def stations = @stations ||= CONFIG.fetch("stations").merge(master_entries.select { |entry| entry["kind"] == "station" }.index_by { |entry| entry.fetch("slug") })

  def definition(kind, slug)
    config = (kind == "region" ? regions : stations)[slug]
    config&.merge("kind" => kind, "slug" => slug)
  end

  def path(entry)
    entry.fetch("kind") == "region" ? geographic_region_path(entry.fetch("slug")) : geographic_station_path(entry.fetch("slug"))
  end

  # One scalar query is shared by geographic and discovery counts on a cache miss.
  def source_rows
    raise SeoSnapshot::Unavailable, "source rows are build-only" if SeoSnapshot.strict? && !SeoSnapshot.builder
    source = SeoSnapshot.builder || (@fallback_source ||= SeoSnapshotSource.new)
    return @source_rows if @source_rows && @source_rows_source.equal?(source)
    @source_rows_source = source
    @source_rows = begin
      genre_keys = Hash.new { |hash, key| hash[key] = [] }
      SeoGenreMaster.snapshot.each { |slug, config| config.fetch("ids").each { |id| genre_keys[id] << "genre/#{slug}" } }
      SeoSourceRows::View.new(source.approved_rows, transform: ->(row) { row.merge(seo_genre_keys: genre_keys[row.fetch(:id)]) })
    end
  end

  def statistics
    @statistics ||= SeoSnapshot.fetch(:geography) { build_statistics }
  end

  # Only classify shops actually introduced in this article. Publication needs
  # ten matches, so stop checking as soon as that threshold is proven.
  def article_links_for(rows)
    counts = Hash.new(0)
    rows.each do |_id, address, raw_station|
      region = region_key(address)
      next unless region
      counts[["region", region]] += 1
      station = station_key(raw_station, region)
      counts[["station", station]] += 1 if station
    end
    referenced = rows.map(&:first).to_set
    master_entries.each do |entry|
      matches = entry.fetch("ids").count { |id| referenced.include?(id) }
      counts[[entry.fetch("kind"), entry.fetch("slug")]] += matches if matches.positive?
    end
    counts.filter_map do |(kind, slug), matches|
      entry = definition(kind, slug)
      next unless article_published?(entry)
      { path: path(entry), label: "#{entry.fetch('label')}の店舗一覧", matches: matches }
    end
  end

  def article_published?(entry)
    SeoSnapshot.fetch(:article_publication) do
      directory = SeoSnapshot.builder ? GeographicDirectory.new : self
      %w[region station].flat_map do |kind|
        config = kind == "region" ? directory.regions : directory.stations
        config.keys.map do |slug|
          item = directory.definition(kind, slug)
          [directory.path(item), directory.published?(item)]
        end
      end.to_h
    end.fetch(path(entry), false)
  end

  def stats(entry)
    statistics.fetch(entry.fetch("kind")).fetch(entry.fetch("slug"))
  end

  def canonical_path(entry)
    return path(entry) unless entry["master_id"]
    master_canonicals.fetch(entry.fetch("master_id"))
  end

  def master_canonicals
    @master_canonicals ||= SeoSnapshot.fetch(:geography_canonicals) do
      seen = {}
      %w[region station].each do |kind|
        CONFIG.fetch(kind == "region" ? "regions" : "stations").each_key do |slug|
          item = definition(kind, slug)
          seen[SeoIdSet.fingerprint(stats(item).fetch("ids"))] ||= path(item)
        end
      end
      master_entries.to_h do |item|
        signature = SeoIdSet.fingerprint(stats(item).fetch("ids"))
        seen[signature] ||= path(item)
        [item.fetch("master_id"), seen.fetch(signature)]
      end
    end
  end

  def published?(entry)
    @index_policy ||= SeoIndexPolicy.new
    data = stats(entry)
    @index_policy.eligible?(path(entry), count: data.fetch("count"), ids: data.fetch("ids")) && canonical_path(entry) == path(entry)
  end

  def publication_reason(entry)
    @index_policy ||= SeoIndexPolicy.new
    data = stats(entry)
    reason = @index_policy.reason(path(entry), count: data.fetch("count"), ids: data.fetch("ids"))
    reason == "eligible" && canonical_path(entry) != path(entry) ? "duplicate" : reason
  end

  def published(kind)
    config = kind == "region" ? regions : stations
    config.keys.map { |slug| definition(kind, slug) }.select { |entry| published?(entry) }
      .sort_by { |entry| [-stats(entry).fetch("count"), entry.fetch("slug")] }
  end

  def region_key(address)
    value = address.to_s.delete(" 　").delete_prefix("大阪府")
    # Prefix matching is safe here: all definitions end at a city or ward boundary.
    CONFIG.fetch("regions").find { |_slug, config| value.start_with?(config.fetch("label")) }&.first
  end

  def station_key(raw, region)
    return if region.nil?

    text = raw.to_s.unicode_normalize(:nfkc).strip
    # Use the final distance-to-station statement, not every station mentioned in access directions.
    aliases_by_region.fetch(region, []).find do |name, _slug, pattern|
      text == name || text.match?(pattern)
    end&.fetch(1)
  end

  def scope(entry)
    return AreaNode.active.find(entry.fetch("master_id")).shop_scope(Shop.approved) if entry["master_id"]
    keys = entry.fetch("kind") == "region" ? [entry.fetch("slug")] : entry.fetch("regions")
    conditions = keys.map { "(#{ADDRESS_SQL} LIKE ? OR #{ADDRESS_SQL} LIKE ?)" }
    bindings = keys.flat_map do |key|
      label = ActiveRecord::Base.sanitize_sql_like(regions.fetch(key).fetch("label"))
      ["大阪府#{label}%", "#{label}%"]
    end
    relation = Shop.approved.where(conditions.join(" OR "), *bindings)
    entry.fetch("kind") == "station" ? relation.where(id: stats(entry).fetch("ids").to_a) : relation
  end

  def related(entry)
    if entry["master_id"]
      related_ids = AreaClosure.where(ancestor_id: entry["master_id"]).pluck(:descendant_id) + AreaClosure.where(descendant_id: entry["master_id"]).pluck(:ancestor_id)
      return master_entries.select { |item| item["master_id"] != entry["master_id"] && related_ids.include?(item["master_id"]) }.select { |item| published?(item) }
    end
    if entry.fetch("kind") == "region"
      published("station").select { |station| station.fetch("regions").include?(entry.fetch("slug")) }
    else
      entry.fetch("regions").map { |key| definition("region", key) }.select { |region| published?(region) }
    end
  end

  def links_for(shop)
    region = region_key(shop.address)
    master_links = master_entries.select { |entry| entry.fetch("ids").include?(shop.id) && published?(entry) }
    return master_links unless region

    station = station_key(shop.nearest_station, region)
    [definition("region", region), station && definition("station", station)].compact
      .select { |entry| published?(entry) } + master_links
  end

  private

  def aliases_by_region
    @aliases_by_region ||= begin
      result = Hash.new { |hash, key| hash[key] = [] }
      CONFIG.fetch("stations").each do |slug, config|
        config.fetch("aliases").uniq.each do |name|
          pattern = /(?:\A|[\s「」『』。・\/]|(?:徒歩|歩いて)?\d+分)#{Regexp.escape(name)}(?:\([^)]*\))?から[\d,]+m\z/
          config.fetch("regions").each { |region| result[region] << [name, slug, pattern] }
        end
      end
      result.transform_values { |values| values.sort_by { |name, _slug, _pattern| -name.length } }
    end
  end

  def build_statistics
    result = { "region" => {}, "station" => {} }
    { "region" => regions, "station" => stations }.each do |kind, entries|
      entries.each_key { |slug| result[kind][slug] = { "count" => 0, "genres" => {}, "ids" => SeoIdSet.new, "facets" => {} } }
    end
    master_targets = Hash.new { |hash, key| hash[key] = [] }
    master_entries.each { |entry| entry.fetch("ids").each { |id| master_targets[id] << [entry.fetch("kind"), entry.fetch("slug")] } }
    # Scalar fields only; no shop objects, photos, reviews, or per-region database queries.
    source_rows.each do |row|
      id, address, raw_station, genre, genre_other = row.values_at(:id, :address, :nearest_station, :genre, :genre_other)
      region = region_key(address)
      station = station_key(raw_station, region)
      facet_keys = GeographicFacets.keys_for(row)
      targets = [["region", region], ["station", station]] + master_targets.fetch(id, [])
      targets.each do |kind, slug|
        next unless slug
        data = result[kind][slug]
        data["count"] += 1
        data["ids"] << id
        facet_keys.each do |key|
          facet = data["facets"][key] ||= { "count" => 0, "ids" => SeoIdSet.new, "genres" => {} }
          facet["count"] += 1
          facet["ids"] << id
          (row[:seo_genre_tokens] || ShopGenreFilter.tokens(genre, genre_other)).reject { |name| name == "その他" }.each do |name|
            facet["genres"][name] = facet["genres"].fetch(name, 0) + 1
          end
        end
        genre.to_s.split(/[、,，\/／\s]+/).reject { |name| name.blank? || name == "その他" }.uniq.each do |name|
          data["genres"][name] = data["genres"].fetch(name, 0) + 1
        end
      end
    end
    result.each_value do |entries|
      entries.each_value do |data|
        data.fetch("ids").seal
        data.fetch("facets").each_value { |facet| facet.fetch("ids").seal }
      end
    end
    result
  end
end
