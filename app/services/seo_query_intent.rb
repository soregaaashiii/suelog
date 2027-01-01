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
      names = [entry["label"], *Array(entry["aliases"])].flat_map { |name| [name, name.delete_suffix("駅")] }.uniq
      matched = names.select { |name| name.length >= 2 && text.include?(name.downcase) }
      [entry, matched.map(&:length).max] if matched.any?
    end
    return unless matches.any?
    longest = matches.map(&:last).max
    entries = matches.select { |_entry, length| length == longest }.map(&:first)
    return unless entries.one?
    genres = GeographicFacets.genres.select { |_slug, config| config.fetch("terms").any? { |term| text.include?(term) } }.keys
    smoking = {
      "seat-smoking" => /席.*(?:吸|喫煙)|喫煙席/,
      "smoking-room" => /喫煙所|喫煙室|喫煙ブース/,
      "heated-only" => /加熱式|電子(?:タバコ|たばこ)/,
      "paper" => /紙(?:巻き)?(?:タバコ|たばこ)|紙煙草/
    }.select { |_key, pattern| text.match?(pattern) }.keys
    return unless genres.one? && smoking.one?
    "#{directory.path(entries.first)}/genre/#{genres.first}/smoking/#{smoking.first}"
  end
end
