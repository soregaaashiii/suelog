module SearchConsoleApi
  class Rollup
    PHASES = %w[current_pages previous_pages current_queries previous_queries].freeze
    BATCH_SIZE = 500

    def self.enqueue(property:, search_type:, finish: Config.available_date)
      runs = SearchConsoleSyncRun.where(kind: "daily", property: property, search_type: search_type,
        state: "completed", data_date: (finish-55)..finish).pluck(:data_date, :search_console_import_id)
      return unless runs.size == 56 && runs.all?(&:last)
      dates = runs.to_h
      configuration = { "current_ids" => ((finish-27)..finish).map { |day| dates.fetch(day) },
        "previous_ids" => ((finish-55)..(finish-28)).map { |day| dates.fetch(day) } }
      key = Digest::SHA256.hexdigest(["rollup",property,search_type,finish.iso8601,configuration].to_json)
      SearchConsoleSyncRun.find_or_create_by!(sync_key: key) do |run|
        run.assign_attributes(kind: "rollup", property: property, search_type: search_type,
          data_date: finish, phase: PHASES.first, configuration: configuration)
      end
    end

    def self.report_attributes(run)
      { period_start: run.data_date-27, period_end: run.data_date, previous_start: run.data_date-55,
        previous_end: run.data_date-28, state: "collecting", source_kind: "api_rollup",
        current_filename: "Search Console API 28日集計", previous_filename: "Search Console API 前28日集計",
        search_context: "#{run.property} / #{run.search_type} / PT日付・日別確定データを集計。APIの上位行のみ、欠落は0と断定しない" }
    end

    def perform(payload)
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        run = SearchConsoleSyncRun.find(payload[:id])
        run.with_lock do
          return :superseded unless run.state == "running" && run.lease_token == payload[:token]
          connection.execute("SET LOCAL statement_timeout = '5s'") if connection.adapter_name == "PostgreSQL"
          phase = run.phase
          raise Worker::InvalidResponse unless PHASES.include?(phase)
          previous = phase.start_with?("previous")
          queries = phase.end_with?("queries")
          model = queries ? SearchConsoleQueryMetric : SearchConsolePageMetric
          key = queries ? :row_key : :path
          fields = queries ? %i[row_key query path] : [:path]
          ids = run.configuration.fetch(previous ? "previous_ids" : "current_ids")
          scope = model.where(search_console_import_id: ids, period: 0)
          scope = scope.where("#{key} > ?", run.cursor) if run.cursor
          aggregate = scope.group(*fields).order(key).limit(BATCH_SIZE)
          rows = aggregate.pluck(*fields, Arel.sql("SUM(clicks)"), Arel.sql("SUM(impressions)"),
            Arel.sql("SUM(CASE WHEN position IS NOT NULL THEN position * impressions ELSE 0 END)"),
            Arel.sql("SUM(CASE WHEN position IS NOT NULL THEN impressions ELSE 0 END)"))
          now = Time.current
          values = rows.map do |row|
            identity = fields.zip(row.first(fields.size)).to_h
            clicks, impressions, weighted, weight = row.drop(fields.size)
            identity.merge(search_console_import_id: payload[:report_id], period: previous ? 1 : 0,
              clicks: clicks, impressions: impressions, position: weight.to_i.positive? ? BigDecimal(weighted.to_s)/weight : nil,
              created_at: now, updated_at: now)
          end
          unique = queries ? :idx_gsc_query_api_identity : :index_search_console_metrics_on_import_period_path
          model.upsert_all(values, unique_by: unique, update_only: %i[clicks impressions position updated_at], record_timestamps: false) if values.any?
          stats = run.statistics.merge(phase => run.statistics.fetch(phase,0) + rows.size)
          if rows.size < BATCH_SIZE
            next_phase = PHASES[PHASES.index(phase)+1]
            if next_phase
              run.update!(state: "pending", phase: next_phase, cursor: nil, statistics: stats,
                lease_token: nil, lease_until: nil, attempts: 0)
            else
              run.search_console_import.update!(state: "completed", statistics: { "source" => "api_rollup",
                "coverage" => "APIが返した日別上位行を集計。匿名化・行数上限による欠落あり",
                "current" => { "matched" => stats.fetch("current_pages",0), "total" => stats.fetch("current_pages",0), "unmatched" => 0 },
                "previous" => { "matched" => stats.fetch("previous_pages",0), "total" => stats.fetch("previous_pages",0), "unmatched" => 0 },
                "queries" => { "current" => { "matched" => stats.fetch("current_queries",0), "page_dimension" => true },
                  "previous" => { "matched" => stats.fetch("previous_queries",0), "page_dimension" => true } } })
              run.update!(state: "completed", phase: "done", statistics: stats, finished_at: now,
                lease_token: nil, lease_until: nil, attempts: 0)
            end
          else
            run.update!(state: "pending", cursor: rows.last.first, statistics: stats, lease_token: nil, lease_until: nil, attempts: 0)
          end
          :processed
        end
      end
    end
  end
end
