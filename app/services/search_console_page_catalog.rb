# frozen_string_literal: true

# Keep the normal inventory bounded. Only add record URLs observed in the chosen
# report; importing resolves public records in bulk, not one query per CSV row.
class SearchConsolePageCatalog < SeoPageCatalog
  MAIN_PAGES = { "/" => "ホーム", "/map" => "近くで探す", "/articles" => "記事一覧", "/areas" => "地域・駅一覧", "/statistics" => "掲載店舗データ", "/guide/smoking" => "喫煙条件の見方", "/en/guide/smoking" => "English smoking guide" }.freeze

  def initialize(directory = GeographicDirectory.new, report: nil)
    super(directory)
    @report = report
  end

  def rows
    @analysis_rows ||= super + extra_rows(@report ? @report.page_metrics.distinct.pluck(:path) : [])
  end

  def each_row
    return enum_for(:each_row) unless block_given?
    generated_rows.each { |row| yield row }
    return unless @report
    exact = MAIN_PAGES.keys + LegacySeoPages.new.definitions.map { |entry| entry[:path] }
    scope = @report.page_metrics.where("path LIKE '/shops/%' OR path LIKE '/articles/%' OR path IN (?)", exact)
    cursor = nil
    loop do
      batch = scope
      batch = batch.where("path > ?", cursor) if cursor
      paths = batch.distinct.order(:path).limit(500).pluck(:path)
      break if paths.empty?
      extra_rows(paths).each { |row| yield row }
      cursor = paths.last
      break if paths.size < 500
    end
  end

  def counts
    @counts ||= each_row.each_with_object(STATUSES.keys.to_h { |status| [status, 0] }.merge("total" => 0)) do |row, counts|
      counts[row[:status]] += 1
      counts["total"] += 1
    end
  end

  def eligible_paths(paths)
    known = rows.map { |row| row.fetch(:path) }.to_set
    known | extra_rows(paths).map { |row| row.fetch(:path) }.to_set
  end

  private

  def extra_rows(paths)
    paths = paths.to_set
    result = MAIN_PAGES.filter_map { |path, label| record_row(path, label, "main") if paths.include?(path) }
    if (statistics = result.find { |row| row[:path] == "/statistics" }) && !PublicAreaStatistics.new.available?
      statistics.merge!(status: "noindex", reason: "no_published_statistics")
    end
    legacy = LegacySeoPages.new
    legacy.definitions.each do |entry|
      next unless paths.include?(entry[:path])
      state = legacy.decision(entry)
      row = record_row(entry[:path], entry[:label], "legacy", count: state[:count])
      row.merge!(status: state[:count].zero? ? "not_found" : (state[:published] ? "index" : "noindex"),
        canonical: state[:count].zero? ? nil : HOST + state[:canonical], reason: state[:reason], editable: true)
      result << row
    end
    ids = paths.filter_map { |path| path.match(%r{\A/shops/([1-9][0-9]{0,17})\z})&.[](1)&.to_i }
    ids.each_slice(500) do |batch|
      Shop.public_listing.where(id: batch).pluck(:id, :name).each do |id, name|
        result << record_row("/shops/#{id}", name, "shop", id: id, count: 1)
      end
    end
    slugs = paths.filter_map { |path| path.match(%r{\A/articles/([a-z0-9-]{1,200})\z})&.[](1) }
    slugs.each_slice(500) do |batch|
      Article.published.where(slug: batch).pluck(:id, :slug, :title).each do |id, slug, title|
        result << record_row("/articles/#{slug}", title, "article", id: id)
      end
    end
    result
  end

  def record_row(path, label, kind, id: nil, count: nil)
    { path: path, url: HOST + path, label: label, kind: kind, geography_kind: kind,
      count: count, parent_count: nil, canonical: HOST + path, status: "index",
      reason: "public_page", editable: false, record_id: id }
  end
end
