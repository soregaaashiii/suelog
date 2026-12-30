# frozen_string_literal: true

class SearchConsoleQueryOpportunities
  def initialize(report, catalog: SearchConsolePageCatalog.new)
    @report, @catalog = report, catalog
  end

  def call
    return [] unless @report
    current = @report.query_metrics.period_current.pluck(:query, :path, :clicks, :impressions, :position)
    previous = @report.query_metrics.period_previous.pluck(:query, :path, :clicks, :impressions, :position).group_by(&:first)
    pages = @catalog.rows.index_by { |row| row[:path] }
    current.group_by(&:first).map do |query, rows|
      values = aggregate(rows)
      paths = rows.map { |row| row[1] }.compact.uniq
      candidate = SeoQueryIntent.new.candidate_path(query) if values[:impressions] >= 100
      candidate_row = pages[candidate]
      prior = previous[query] && aggregate(previous[query])
      { query: query, **values, paths: paths,
        page_comparison: paths.size > 1,
        candidate_path: candidate, candidate_state: (candidate_row ? candidate_row[:status] : (candidate && GeographicPageMetadata.definition(candidate) ? "not_found" : nil)),
        click_change: prior && values[:clicks] - prior[:clicks],
        position_change: prior && values[:position] && prior[:position] && values[:position] - prior[:position] }
    end.sort_by { |row| [-row[:impressions], row[:query]] }.first(100)
  end

  private

  def aggregate(rows)
    clicks = rows.sum { |row| row[2] }
    impressions = rows.sum { |row| row[3] }
    positioned = rows.select { |row| row[4] && row[3].positive? }
    weight = positioned.sum { |row| row[3] }
    { clicks: clicks, impressions: impressions, ctr: impressions.positive? ? clicks.fdiv(impressions) * 100 : nil,
      position: weight.positive? ? positioned.sum { |row| row[4] * row[3] } / weight : nil }
  end
end
