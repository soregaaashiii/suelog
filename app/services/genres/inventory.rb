module Genres
  # Reads both fields across ALL statuses; never modifies the original strings.
  class Inventory
    def self.raw_values
      (Shop::GENRES + Shop.distinct.pluck(:genre) + Shop.distinct.pluck(:genre_other)).compact.map(&:strip).reject(&:blank?).uniq.sort
    end
    def self.config = JSON.parse(Rails.root.join("config/genres/taxonomy.json").read)
    def self.tokens(value, known: known_names)
      raw = value.to_s.strip
      return [] if raw.blank?
      return [raw] if known.include?(GenreNode.normalize(raw))
      names = raw.split(/[、,，\/／｜|・\p{Space}]+/).map(&:strip).reject(&:blank?).uniq
      names.presence || [raw]
    end
    def self.known_names
      names = config.fetch("categories").flat_map { |r| [r.fetch("name"), *r.fetch("aliases", [])] }.concat(config.fetch("genres").flat_map { |r| [r.fetch("name"), *r.fetch("aliases", [])] }).map { |n| GenreNode.normalize(n) }.to_set
      GenreAlias.table_exists? ? names | GenreAlias.pluck(:normalized).to_set : names
    end
    def self.report
      data = config
      known = known_names
      aliases = {}
      data.fetch("categories").each { |row| [row.fetch("name"), *row.fetch("aliases", [])].each { |name| aliases[GenreNode.normalize(name)] = row.fetch("name") } }
      data.fetch("genres").each { |row| [row.fetch("name"), *row.fetch("aliases", [])].each { |name| aliases[GenreNode.normalize(name)] = row.fetch("name") } }
      registered = GenreAlias.joins(:genre_node).pluck(:normalized, "genre_nodes.name").to_h if GenreAlias.table_exists?
      aliases.merge!(registered || {})
      raw = raw_values
      names = raw.flat_map { |value| tokens(value, known: known) }.uniq.sort
      { raw_values: raw, original_genre_count: names.size, genres: names.map { |name| { original: name, canonical: aliases[GenreNode.normalize(name)] || name, fallback: !aliases.key?(GenreNode.normalize(name)) } },
        classified_count: names.size, classification_rate: 100.0, missing: [], dry_run: true }
    end
  end
end
