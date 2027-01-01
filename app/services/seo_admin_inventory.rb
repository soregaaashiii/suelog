# frozen_string_literal: true

class SeoAdminInventory
  attr_reader :candidate_counts

  def initialize(catalog:, report:, page:, query:, kind:, status:, reason:, performance:, sort:, task_status:, comparison:)
    @catalog, @report = catalog, report
    @query, @kind, @status, @reason = query.to_s.unicode_normalize(:nfkc).downcase.split, kind, status, reason
    @filter, @sort, @task_status, @comparison = performance, sort, task_status, comparison
    @candidate_counts = Hash.new(0)
    @worklist = SeoPageWorklist.new(report).streaming!
    ordering = SearchConsolePerformance.new(nil)
    @sorter = SeoSortedPage.new(page: page) do |row|
      if SearchConsolePerformance::SORTS.key?(@sort)
        ordering.sort_key(row, @sort)
      elsif @sort == "url"
        [row[:path]]
      else
        [@sort == "shops_asc" ? row[:count].to_i : -row[:count].to_i, row[:path]]
      end
    end
  end

  def call
    @catalog.each_row.each_slice(500) do |batch|
      performance = SearchConsolePerformance.new(@report, paths: batch.map { |row| row.fetch(:path) })
      annotated = performance.apply(batch)
      annotated.each { |row| row[:performance][:candidates].each { |flag| @candidate_counts[flag] += 1 } }
      matched = annotated.select { |row| matches?(row) }
      matched = performance.apply(matched, filter: @filter)
      @worklist.apply(matched, status: @task_status, comparison: @comparison).each { |row| @sorter.add(row) }
    end
    [@sorter.result, @sorter.total_count]
  ensure
    @sorter.close
  end

  private

  def matches?(row)
    (!SeoPageCatalog::KINDS.key?(@kind) || row[:kind] == @kind) &&
      (!SeoPageCatalog::STATUSES.key?(@status) || row[:status] == @status) &&
      (!SeoPageCatalog::REASONS.key?(@reason) || row[:reason] == @reason) &&
      @query.all? { |word| "#{row[:label]} #{row[:url]}".unicode_normalize(:nfkc).downcase.include?(word) }
  end
end
