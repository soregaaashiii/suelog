# frozen_string_literal: true

class GeographicFacets
  GENRES = {
    "izakaya" => { "label" => "居酒屋", "terms" => [ "居酒屋" ] },
    "cafe" => { "label" => "カフェ・喫茶店", "terms" => [ "カフェ", "喫茶店" ] },
    "bar" => { "label" => "バー・パブ", "terms" => [ "バー", "パブ" ] },
    "yakiniku" => { "label" => "焼肉", "terms" => [ "焼肉" ] },
    "yakitori" => { "label" => "焼き鳥", "terms" => [ "焼き鳥", "焼鳥" ] },
    "ramen" => { "label" => "ラーメン", "terms" => [ "ラーメン" ] },
    "sushi" => { "label" => "寿司", "terms" => [ "寿司" ] },
    "washoku" => { "label" => "和食・日本料理", "terms" => [ "和食", "日本料理" ] }
  }.freeze
  SMOKING = {
    "seat-smoking" => { "label" => "席で喫煙可" },
    "smoking-room" => { "label" => "喫煙所あり" },
    "heated-only" => { "label" => "加熱式のみ対応" },
    "paper" => { "label" => "紙タバコ対応" }
  }.freeze
  SMOKING_COLUMNS = %i[smoking_area smoking_type smoking_area_2 smoking_type_2 smoking_condition_schedules smoking_unverified].freeze
  MIN_DIFFERENCE = 3
  MAX_PARENT_SHARE = 0.9

  def initialize(directory = GeographicDirectory.new)
    @directory = directory
  end

  def self.genres = GENRES.merge(SeoGenreMaster.snapshot)
  def genres = @genres ||= self.class.genres

  def definitions
    @definitions ||= [ [ "genre", genres ], [ "smoking", SMOKING ] ].flat_map { |kind, configs| configs.map { |slug, config| config.except("ids").merge("kind" => kind, "slug" => slug) } }
  end

  def compound_definition(genre, smoking)
    return unless genres.key?(genre) && SMOKING.key?(smoking)
    genres.fetch(genre).except("ids").merge("kind" => "compound", "slug" => "#{genre}/smoking/#{smoking}", "genre_slug" => genre, "smoking_slug" => smoking, "label" => "#{genres.fetch(genre).fetch("label")}・#{SMOKING.fetch(smoking).fetch("label")}")
  end

  def definitions_for(entry)
    @definitions_by_entry ||= {}
    @definitions_by_entry[[ entry.fetch("kind"), entry.fetch("slug") ]] ||= begin
      available = @directory.stats(entry).fetch("facets")
      definitions.select { |facet| (!entry["master_id"] && !facet["master_id"]) || available.key?(key(facet)) } +
        available.keys.filter_map do |key|
          match = key.match(%r{\Agenre/([a-z0-9-]+)/smoking/([a-z0-9-]+)\z})
          compound_definition(match[1], match[2]) if match
        end
    end
  end

  def definition(kind, slug)
    definitions.find { |facet| facet.fetch("kind") == kind && facet.fetch("slug") == slug }
  end

  def self.keys_for(row)
    tokens = row[:seo_genre_tokens] || ShopGenreFilter.tokens(row[:genre], row[:genre_other])
    genres = GENRES.filter_map { |slug, config| "genre/#{slug}" if (tokens & config.fetch("terms")).any? }
    genres += Array(row[:seo_genre_keys])
    smoking = smoking_keys(row)
    genres + smoking + genres.product(smoking).map { |genre, condition| "#{genre}/#{condition}" }
  end

  # Match the public badges: legacy secondary fields are not displayed unless
  # advanced schedules are active. Time restrictions remain on each shop card.
  def self.smoking_keys(row)
    rules = row[:smoking_condition_schedules].to_h
    advanced = rules.values.any? { |rule| rule.to_h["mode"].present? || rule.to_h["situation_note"].present? }
    conditions = [ [ row[:smoking_area], row[:smoking_type], rules["primary"].to_h ] ]
    if advanced && (row[:smoking_area_2].present? || row[:smoking_type_2].present?)
      conditions << [ row[:smoking_area_2], row[:smoking_type_2], rules["secondary"].to_h ]
    end
    usable = conditions.reject { |_area, _type, rule| rule["situation_note"].present? }
    keys = []
    if row[:smoking_unverified] == false
      keys << "smoking/seat-smoking" if usable.any? { |area, _type, _rule| [ 1, "all_smoking" ].include?(area) }
      keys << "smoking/smoking-room" if usable.any? { |area, _type, _rule| [ 0, "separated" ].include?(area) }
      if conditions.all? { |area, type, rule| [ 0, 1, "separated", "all_smoking" ].include?(area) && [ 1, "electronic_only" ].include?(type) && rule["situation_note"].blank? }
        keys << "smoking/heated-only"
      end
    end
    # Registration and verification are separate: retain the public unverified badge.
    if usable.any? { |area, type, _rule| [ 0, 1, "separated", "all_smoking" ].include?(area) && [ 0, 2, "both_ok", "paper_only" ].include?(type) }
      keys << "smoking/paper"
    end
    keys
  end

  def key(facet) = facet.fetch("kind") == "compound" ? "genre/#{facet.fetch('slug')}" : "#{facet.fetch('kind')}/#{facet.fetch('slug')}"
  def path(entry, facet) = "#{@directory.path(entry)}/#{key(facet)}"

  def stats(entry, facet)
    @directory.stats(entry).fetch("facets").fetch(key(facet), { "count" => 0, "ids" => [], "genres" => {} })
  end

  def scope(entry, facet)
    base = @directory.scope(entry)
    if facet.fetch("kind") == "genre"
      return facet["master_id"] ? GenreNode.active.find(facet["master_id"]).shop_scope(base) : ShopGenreFilter.apply(base, facet.fetch("terms"))
    end

    if facet.fetch("kind") == "compound"
      base = facet["master_id"] ? GenreNode.active.find(facet["master_id"]).shop_scope(base) : ShopGenreFilter.apply(base, facet.fetch("terms"))
    end
    smoking_key = facet.fetch("kind") == "compound" ? "smoking/#{facet.fetch('smoking_slug')}" : key(facet)
    # Empty schedules use only primary enum fields. Keep that exact predicate
    # in SQL instead of transferring every shop's JSON to every public request.
    # Nonempty/legacy schedules retain the complete existing Ruby classifier.
    empty_schedule = "shops.smoking_condition_schedules IS NULL OR CAST(shops.smoking_condition_schedules AS TEXT) IN ('{}', 'null')"
    detailed_ids = base.where.not(empty_schedule).reorder(nil).pluck(:id, *SMOKING_COLUMNS).filter_map do |id, *values|
      id if self.class.smoking_keys(SMOKING_COLUMNS.zip(values).to_h).include?(smoking_key)
    end
    simple = base.where(empty_schedule)
    simple = case smoking_key
    when "smoking/paper"
      simple.where(smoking_area: %w[separated all_smoking], smoking_type: %w[both_ok paper_only])
    when "smoking/seat-smoking"
      simple.where(smoking_unverified: false, smoking_area: "all_smoking")
    when "smoking/smoking-room"
      simple.where(smoking_unverified: false, smoking_area: "separated")
    when "smoking/heated-only"
      simple.where(smoking_unverified: false, smoking_area: %w[separated all_smoking], smoking_type: "electronic_only")
    else
      base.none
    end
    detailed_ids.empty? ? simple : simple.or(base.where(id: detailed_ids))
  end

  def heading(context, facet)
    return "#{context}の#{SMOKING.fetch(facet.fetch('smoking_slug')).fetch('label')}の#{genres.fetch(facet.fetch('genre_slug')).fetch('label')}" if facet.fetch("kind") == "compound"
    facet.fetch("kind") == "genre" ? "#{context}で喫煙できる#{facet.fetch('label')}" : "#{context}の#{facet.fetch('label')}の店"
  end

  def published(entry)
    definitions_for(entry).select { |facet| decision(entry, facet).fetch(:published) }
  end

  def all_published
    parents.flat_map { |entry| published(entry).map { |facet| [ entry, facet ] } }
  end

  def decision(entry, facet)
    decisions.fetch(path(entry, facet)) do
      { published: false, canonical: path(entry, facet), reason: stats(entry, facet).fetch("count").zero? ? "no_shops" : "insufficient_shops" }
    end
  end

  private

  def parents
    @parents ||= %w[region station].flat_map { |kind| @directory.published(kind) }
  end

  def decision_parent_path(entry, facet, result)
    result.fetch(path(entry, facet), { canonical: path(entry, facet) }).fetch(:canonical)
  end

  def fingerprint(ids) = SeoIdSet.fingerprint(ids)

  def decisions
    @decisions ||= SeoSnapshot.fetch(:facet_decisions) do
      policy = SeoIndexPolicy.new
      seen = {}
      parents.each { |entry| seen[fingerprint(@directory.stats(entry).fetch("ids"))] ||= @directory.path(entry) }
      result = {}
      parents.each do |entry|
        parent_count = @directory.stats(entry).fetch("count")
        definitions_for(entry).each do |facet|
          compound = facet.fetch("kind") == "compound"
          parent_facet = definition("genre", facet["genre_slug"]) if compound
          parent_count = compound ? stats(entry, parent_facet).fetch("count") : @directory.stats(entry).fetch("count")
          parent_path = compound ? decision_parent_path(entry, parent_facet, result) : @directory.path(entry)
          candidate_path = path(entry, facet)
          data = stats(entry, facet)
          count = data.fetch("count")
          canonical = candidate_path
          published = policy.eligible?(candidate_path, count: count, ids: data.fetch("ids"))
          reason = policy.reason(candidate_path, count: count, ids: data.fetch("ids"))
          if published && (parent_count - count < MIN_DIFFERENCE || count.fdiv(parent_count) > MAX_PARENT_SHARE) &&
              !policy.retain_intent?(candidate_path, parent_path, ids: data.fetch("ids"))
            published = false
            canonical = parent_path
            reason = "near_parent"
          elsif published
            signature = fingerprint(data.fetch("ids"))
            if seen.key?(signature) && !policy.retain_intent?(candidate_path, seen.fetch(signature), ids: data.fetch("ids"))
              published = false
              canonical = seen.fetch(signature)
              reason = "duplicate"
            else
              seen[signature] ||= candidate_path
            end
          end
          result[candidate_path] = { published: published, canonical: canonical, reason: reason }
        end
      end
      result
    end
  end
end
