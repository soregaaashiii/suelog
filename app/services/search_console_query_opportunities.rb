# frozen_string_literal: true

class SearchConsoleQueryOpportunities
  def initialize(report, catalog: SearchConsolePageCatalog.new)
    @report, @catalog = report, catalog
  end

  def call
    return [] unless @report
    current_scope = @report.query_metrics.period_current
    current = grouped(current_scope.order(Arel.sql("SUM(impressions) DESC"), :query).limit(100))
    queries = current.map(&:first)
    previous = grouped(@report.query_metrics.period_previous.where(query: queries)).to_h
    path_counts = current_scope.where(query: queries).group(:query).distinct.count(:path)
    urls = current_scope.where(query: queries).where.not(path: nil)
      .select("query", "path", Arel.sql("ROW_NUMBER() OVER (PARTITION BY query ORDER BY impressions DESC, id) AS query_row"))
    paths_by_query = SearchConsoleQueryMetric.unscoped.from("(#{urls.to_sql}) ranked_queries")
      .where("query_row <= 6").pluck(Arel.sql("ranked_queries.query"), Arel.sql("ranked_queries.path")).group_by(&:first)
    intent = SeoQueryIntent.new
    candidates = current.to_h { |query, values| [ query, values[:impressions] >= 100 ? intent.candidate_path(query) : nil ] }
    wanted = candidates.values.compact.to_set
    pages = @catalog.generated_rows.select { |row| wanted.include?(row[:path]) }.index_by { |row| row[:path] }
    current.map do |query, values|
      paths = paths_by_query.fetch(query, []).map(&:last).uniq
      path_count = path_counts.fetch(query, 0)
      candidate = candidates[query]
      candidate_row = pages[candidate]
      prior = previous[query]
      { query: query, **values, paths: paths,
        path_count: path_count, paths_truncated: path_count > paths.size, page_comparison: path_count > 1,
        candidate_path: candidate, candidate_state: (candidate_row ? candidate_row[:status] : (candidate && GeographicPageMetadata.definition(candidate) ? "not_found" : nil)),
        candidate_reason: candidate_row && candidate_row[:reason],
        candidate_unobserved: candidate_row && paths.any? && path_count <= paths.size && !paths.include?(candidate),
        near_top: values[:impressions] >= 100 && values[:position] && values[:position].between?(4, 20),
        click_change: prior && values[:clicks] - prior[:clicks],
        position_change: prior && values[:position] && prior[:position] && values[:position] - prior[:position] }
    end
  end

  private

  def grouped(scope)
    scope.group(:query).pluck(:query, Arel.sql("SUM(clicks)"), Arel.sql("SUM(impressions)"),
      Arel.sql("SUM(CASE WHEN position IS NOT NULL AND impressions > 0 THEN position * impressions ELSE 0 END)"),
      Arel.sql("SUM(CASE WHEN position IS NOT NULL AND impressions > 0 THEN impressions ELSE 0 END)")).map do |query, clicks, impressions, weighted, weight|
      [ query, { clicks: clicks, impressions: impressions, ctr: impressions.positive? ? clicks.fdiv(impressions)*100 : nil,
        position: weight.to_i.positive? ? BigDecimal(weighted.to_s)/weight : nil } ]
    end
  end
end
