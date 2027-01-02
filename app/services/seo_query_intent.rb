# frozen_string_literal: true

# Recognize only unambiguous, already-known labels. Never invent locations.
class SeoQueryIntent
  def candidate_path(query)
    text = query.to_s.unicode_normalize(:nfkc).downcase.delete(" 　")
    directory = @directory ||= GeographicDirectory.new
    entries = @entries ||= %w[region station].flat_map do |kind|
      configs = kind == "region" ? directory.regions : directory.stations
      configs.keys.map { |slug| directory.definition(kind, slug) }
    end
    matches = entries.filter_map do |entry|
      names = [ entry["label"], *Array(entry["aliases"]) ].flat_map { |name| [ name, name.delete_suffix("駅") ] }.uniq
      matched = names.map { |name| name.unicode_normalize(:nfkc).downcase.delete(" 　/／｜|") }.select { |name| name.length >= 2 && text.include?(name) }
      [ entry, matched.map(&:length).max ] if matched.any?
    end
    return unless matches.any?
    longest = matches.map(&:last).max
    entries = matches.select { |_entry, length| length == longest }.map(&:first)
    if entries.many?
      return unless entries.all? { |entry| directory.stats(entry).fetch("count").positive? }
      legacy = entries.reject { |entry| entry["master_id"] }
      if legacy.one? && entries.map { |entry| entry.fetch("kind") }.uniq.one? &&
          entries.map { |entry| SeoIdSet.fingerprint(directory.stats(entry).fetch("ids")) }.uniq.one?
        entries = legacy
      else
        canonical_bases = entries.map { |entry| directory.canonical_path(entry) }.uniq
        return unless canonical_bases.one?
        entries = entries.select { |entry| directory.path(entry) == canonical_bases.first }
      end
    end
    return unless entries.one?
    genres = (@genres ||= GeographicFacets.genres).select { |_slug, config| config.fetch("terms").any? { |term| text.include?(term) } }.keys
    smoking = {
      "seat-smoking" => /席.*(?:吸|喫煙)|喫煙席/,
      "smoking-room" => /喫煙所|喫煙室|喫煙ブース/,
      "heated-only" => /加熱式|電子(?:タバコ|たばこ)/,
      "paper" => /紙(?:巻き)?(?:タバコ|たばこ)|紙煙草/
    }.select { |_key, pattern| text.match?(pattern) }.keys
    attributes = {
      "equipment/semi-private-room" => /半個室/,
      "equipment/private-room" => /(?<!半)個室/,
      "equipment/all-you-can-drink" => /飲み放題/,
      "hours/late-night" => /深夜|夜中/,
      "hours/daytime" => /昼営業|ランチ|昼間/,
      "budget/under-3000" => /3,?000円(?:以下|以内)/
    }.select { |_key, pattern| text.match?(pattern) }.keys
    return if genres.size > 1 || smoking.size > 1 || attributes.size > 1 || text.match?(/昼飲み|昼呑み|食べ放題/)
    base = directory.path(entries.first)
    if attributes.one?
      return if smoking.any?
      base += "/genre/#{genres.first}" if genres.one?
      candidate = "#{base}/#{attributes.first}"
      candidate if (@discovery ||= ShopDiscoveryPages.new(directory)).definition(candidate)
    elsif genres.one? && smoking.one?
      "#{base}/genre/#{genres.first}/smoking/#{smoking.first}"
    elsif genres.one?
      "#{base}/genre/#{genres.first}"
    elsif smoking.one?
      "#{base}/smoking/#{smoking.first}"
    elsif text.match?(/喫煙|吸える|たばこ|タバコ|煙草/)
      base
    end
  end
end
