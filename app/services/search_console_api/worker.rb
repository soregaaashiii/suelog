require "uri"

module SearchConsoleApi
  class Worker
    BATCH_SIZE = 1_000
    MAX_ROWS = 50_000
    MAX_ATTEMPTS = 5
    class InvalidResponse < StandardError; end

    def initialize(client: Client.new, catalog: nil)
      @client, @catalog = client, catalog
    end

    # One bounded batch. No database lock/connection is acquired by this method
    # around the external request. A token rejects a late, expired lease holder.
    def perform(run_id: nil, now: Time.current)
      payload = claim(run_id, now)
      return :idle unless payload
      if payload.fetch(:kind) == "rollup"
        return Rollup.new.perform(payload)
      end
      rows = @client.query(property: payload[:property], search_type: payload[:search_type],
        day: payload[:day], dimensions: payload[:phase] == "pages" ? ["page"] : %w[page query],
        offset: payload[:offset], limit: BATCH_SIZE)
      raise InvalidResponse unless rows.is_a?(Array) && rows.size <= BATCH_SIZE
      attributes = normalize(rows, payload)
      commit_batch(payload, rows.size, attributes)
    rescue Client::Failure => error
      fail_batch(payload, error, now) if payload
      :failed
    rescue StandardError => error
      fail_batch(payload, error, now) if payload
      raise unless payload
      :failed
    end

    private

    def claim(run_id, now)
      ActiveRecord::Base.connection_pool.with_connection do
        # Running work takes precedence globally, including during a rolling
        # restart. Two workers choose the same row and serialize only the claim.
        scope = SearchConsoleSyncRun.where(state: %w[pending retry_wait running])
          .where("next_attempt_at IS NULL OR next_attempt_at <= ?", now)
          .order(Arel.sql("CASE WHEN state = 'running' THEN 0 ELSE 1 END"), :id)
        cooldown = SearchConsoleSyncRun.where(state: "retry_wait", error_code: %w[http_429 http_500 http_502 http_503 http_504 Failure])
          .where("next_attempt_at > ?", now).exists?
        scope = scope.where(kind: "rollup") if cooldown || SearchConsoleSyncRun.where(state: "blocked").exists?
        run = scope.first
        return if run_id && run&.id != run_id.to_i
        return unless run
        run.with_lock do
          return unless %w[pending retry_wait running].include?(run.state)
          return if run.next_attempt_at && run.next_attempt_at > now
          return if run.state == "running" && run.lease_until && run.lease_until > now
          attributes = run.kind == "rollup" ? Rollup.report_attributes(run) : {
            period_start: run.data_date, period_end: run.data_date, state: "collecting", source_kind: "api_daily",
            current_filename: "Search Console API #{run.data_date}", search_context: "#{run.property} / #{run.search_type} / PT日付・確定データ・API上位行" }
          report = run.search_console_import || SearchConsoleImport.create!(attributes)
          token = SecureRandom.uuid
          run.update!(state: "running", lease_token: token, lease_until: now + 2.minutes,
            started_at: run.started_at || now, search_console_import: report)
          { id: run.id, token: token, kind: run.kind, property: run.property, search_type: run.search_type,
            day: run.data_date, phase: run.phase, offset: run.next_row, report_id: report.id }
        end
      end
    end

    def normalize(rows, payload)
      query_phase = payload[:phase] == "queries"
      paths = rows.filter_map { |row| page_path(Array(row[:keys]).first) }.uniq
      catalog = @catalog || SearchConsolePageCatalog.new
      allowed = catalog.eligible_paths(paths)
      rows.filter_map do |row|
        keys = Array(row[:keys])
        raise InvalidResponse unless keys.size == (query_phase ? 2 : 1)
        clicks, impressions = row.values_at(:clicks, :impressions)
        unless [clicks, impressions].all? { |value| value.is_a?(Numeric) && value.finite? && value >= 0 && value <= (2**63-1) && value.to_i == value } && clicks <= impressions
          raise InvalidResponse
        end
        position = row[:position]
        raise InvalidResponse if position && (!position.is_a?(Numeric) || !position.finite? || position <= 0)
        path = page_path(keys.first)
        next unless path && allowed.include?(path)
        values = { search_console_import_id: payload[:report_id], period: 0, path: path,
          clicks: clicks.to_i, impressions: impressions.to_i, position: impressions.positive? ? position : nil,
          created_at: Time.current, updated_at: Time.current }
        if query_phase
          query = keys.last
          next unless query.is_a?(String) && query.valid_encoding? && query.present? && query.length <= 2000
          values.merge!(query: query, row_key: Digest::SHA256.hexdigest([path,query].to_json))
        end
        values
      end
    end

    def page_path(url)
      uri = URI.parse(url.to_s)
      uri.path if uri.is_a?(URI::HTTPS) && uri.host == "suelog.jp" && uri.port == 443 &&
        !uri.userinfo && !uri.query && !uri.fragment && uri.path.length <= 512
    rescue URI::InvalidURIError
      nil
    end

    def commit_batch(payload, received, attributes)
      ActiveRecord::Base.connection_pool.with_connection do
        run = SearchConsoleSyncRun.find(payload[:id])
        run.with_lock do
          return :superseded unless run.state == "running" && run.lease_token == payload[:token]
          model = payload[:phase] == "pages" ? SearchConsolePageMetric : SearchConsoleQueryMetric
          unique = payload[:phase] == "pages" ? :index_search_console_metrics_on_import_period_path : :idx_gsc_query_api_identity
          # API pages may overlap on equal click counts. Never double-add rows.
          identity = payload[:phase] == "pages" ? :path : :row_key
          attributes = attributes.index_by { |row| row.fetch(identity) }.values
          model.upsert_all(attributes, unique_by: unique, update_only: %i[clicks impressions position updated_at], record_timestamps: false) if attributes.any?
          stats = run.statistics.deep_dup
          item = stats[payload[:phase]] ||= { "total" => 0, "accepted_rows" => 0 }
          item["total"] += received
          item["accepted_rows"] += attributes.size
          next_row = payload[:offset] + received
          finished = received.zero? || next_row >= MAX_ROWS
          item["limit_reached"] = true if next_row >= MAX_ROWS
          if finished && payload[:phase] == "queries"
            report = run.search_console_import
            page_count = report.page_metrics.count
            query_count = report.query_metrics.count
            report.update!(state: "completed", statistics: { "source" => "api", "coverage" => "APIの上位行のみ。匿名化・上限による欠落あり",
              "current" => { "total" => stats.dig("pages","total").to_i, "matched" => page_count, "unmatched" => [stats.dig("pages","total").to_i - page_count,0].max },
              "queries" => { "current" => { "total" => stats.dig("queries","total").to_i, "matched" => query_count, "page_dimension" => true } },
              "api" => stats })
            run.update!(state: "completed", phase: "done", finished_at: Time.current, statistics: stats,
              attempts: 0, lease_token: nil, lease_until: nil, error_code: nil)
          else
            run.update!(state: "pending", phase: finished ? "queries" : payload[:phase], next_row: finished ? 0 : next_row,
              statistics: stats, attempts: 0, lease_token: nil, lease_until: nil, error_code: nil, next_attempt_at: nil)
          end
          :processed
        end
      end
    end

    def fail_batch(payload, error, now)
      ActiveRecord::Base.connection_pool.with_connection do
        run = SearchConsoleSyncRun.find(payload[:id])
        run.with_lock do
          return unless run.lease_token == payload[:token]
          attempts = run.attempts + 1
          status = error.is_a?(Client::Failure) ? error.status : nil
          blocked = [401,403].include?(status)
          transient = (error.is_a?(Client::Failure) && (status.nil? || status == 429 || status.to_i >= 500)) ||
            error.is_a?(ActiveRecord::QueryCanceled) || error.is_a?(ActiveRecord::Deadlocked) || error.is_a?(ActiveRecord::LockWaitTimeout)
          state = blocked ? "blocked" : (transient && attempts < MAX_ATTEMPTS ? "retry_wait" : "failed")
          retry_after = error.is_a?(Client::Failure) && error.retry_after.to_s.match?(/\A\d{1,6}\z/) ? error.retry_after.to_i : 0
          delay = [60 * 2**[attempts-1,8].min, retry_after].max
          run.update!(state: state, attempts: attempts, error_code: status ? "http_#{status}" : error.class.name.demodulize,
            next_attempt_at: state == "retry_wait" ? now + delay : nil, lease_token: nil, lease_until: nil)
        end
      end
    end
  end
end
