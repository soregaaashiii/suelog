# frozen_string_literal: true

class SeoPageWorklist
  def initialize(report)
    @report = report
  end

  def streaming!
    @streaming = true
    self
  end

  def apply(rows, status: nil, comparison: nil)
    tasks = @streaming ? (@all_tasks ||= task_states(nil)) : task_states(rows.map { |row| row.fetch(:path) }.to_set)
    ready = ready_paths(rows)
    rows.filter_map do |row|
      task = tasks.fetch(row[:path], { status: "pending", handled_on: nil, updated_at: nil })
      available = ready.include?(row[:path])
      next if SeoPageTask::STATUSES.key?(status) && task[:status] != status
      next if comparison == "ready" && !available
      next if comparison == "not_ready" && available
      row.merge(task: task, comparison_ready: available)
    end
  end

  private

  def ready_paths(rows)
    return [] unless @report&.comparison?
    paths = rows.select { |r| r.dig(:performance, :current) && r.dig(:performance, :previous) }.map { |r| r[:path] }
    return [] if paths.empty?
    wanted = paths.to_set
    if @streaming
      @ready_candidates ||= revision_ready_paths(nil).to_set
      return paths.select { |path| @ready_candidates.include?(path) }
    end
    revision_ready_paths(wanted)
  end

  def revision_ready_paths(wanted)
    latest = {}
    counts = Hash.new(0)
    range = @report.previous_start.in_time_zone.beginning_of_day..@report.period_end.in_time_zone.end_of_day
    revision_scope = SeoPageRevision.joins(:seo_page_setting)
    each_stored_batch(revision_scope, "seo_page_revisions", ["seo_page_revisions.id", "seo_page_settings.path", "seo_page_revisions.created_at"]) do |batch|
      batch.each do |_id, path, timestamp|
        next if wanted && !wanted.include?(path)
        latest[path] = timestamp # Ascending revision ID matches the prior MAX(id).
        counts[path] += 1 if range.cover?(timestamp)
      end
    end
    latest.filter_map do |path, timestamp|
      day = timestamp.in_time_zone.to_date
      path if @report.previous_end < day && @report.period_start > day && counts[path] == 1
    end
  end

  def task_states(wanted)
    return {} if wanted&.empty?
    result = {}
    each_stored_batch(SeoPageTask.all, "seo_page_tasks", %w[id path status handled_on updated_at]) do |batch|
      batch.each do |_id, path, state, date, updated|
        result[path] = { status: state, handled_on: date, updated_at: updated } if wanted.nil? || wanted.include?(path)
      end
    end
    result
  end

  # Bound SQL by actual stored records, never by the generated page inventory.
  # A finite ceiling keeps concurrent inserts for the next request. No caching:
  # edits, deletes and comparison filters retain their existing behavior.
  def each_stored_batch(scope, table, columns)
    ceiling = scope.maximum("#{table}.id")
    return unless ceiling
    cursor = 0
    loop do
      batch = scope.where("#{table}.id > ? AND #{table}.id <= ?", cursor, ceiling)
        .reorder(Arel.sql("#{table}.id ASC")).limit(500).pluck(*columns)
      break if batch.empty?
      yield batch
      cursor = batch.last.first
      break if cursor >= ceiling || batch.size < 500
    end
  end
end
