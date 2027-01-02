# frozen_string_literal: true

# Read the existing complete generation. No shop scan or request-time aggregates.
class PublicAreaStatistics
  METRICS = { "all" => "掲載店舗", "paper" => "紙タバコ対応の登録店舗", "seat-smoking" => "席喫煙の利用者確認済み店舗",
    "smoking-room" => "喫煙所の利用者確認済み店舗", "izakaya" => "居酒屋", "cafe" => "カフェ・喫茶店" }.freeze

  def initialize(directory = GeographicDirectory.new)
    @directory = directory
  end

  def available?
    %w[region station].any? { |kind| @directory.published(kind).any? }
  end

  def rows(kind:, metric: "all", limit: 20)
    raise ArgumentError unless %w[region station].include?(kind) && METRICS.key?(metric) && (1..20).cover?(limit)
    top = []
    @directory.published(kind).each do |entry|
      data = @directory.stats(entry)
      key = %w[izakaya cafe].include?(metric) ? "genre/#{metric}" : "smoking/#{metric}"
      count = metric == "all" ? data.fetch("count") : data.fetch("facets").dig(key, "count").to_i
      next unless count.positive?
      row = { label: entry.fetch("label"), path: @directory.path(entry), count: count }
      index = top.bsearch_index { |other| ([ -other[:count], other[:path] ] <=> [ -count, row[:path] ]) >= 0 } || top.size
      top.insert(index, row) if index < limit
      top.pop if top.size > limit
    end
    top
  end
end
