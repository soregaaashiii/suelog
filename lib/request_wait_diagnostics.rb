# frozen_string_literal: true

require "json"

# No DB access, request parameters, user identifiers or extra worker threads.
# app measures Rack time, not DNS/TLS. Proxy timestamps are optional and unverified.
class RequestWaitDiagnostics
  def initialize(app)
    @app = app
    @contention_lock = Mutex.new
    @last_contention_sample = -Float::INFINITY
  end

  def call(env)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    queue_ms = proxy_wait_ms(env, Time.now.to_f)
    samples = []
    request_thread = Thread.current
    if env["REQUEST_METHOD"] == "GET" && env["PATH_INFO"].to_s.match?(%r{\A(?:/|/shops/\d+|/(?:areas|stations)/[^/]+(?:/.*)?)\z})
      subscriber = ActiveSupport::Notifications.monotonic_subscribe("sql.active_record") do |_name, first, last, _id, payload|
        next unless Thread.current.equal?(request_thread)
        next if payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name])
        samples << { kind: query_kind(payload), ms: ((last - first) * 1_000).round(1), rows: payload[:row_count].is_a?(Numeric) ? payload[:row_count] : nil }
        samples.sort_by! { |sample| -sample[:ms] }
        samples.pop while samples.size > 5
      end
    end
    status, headers, body = @app.call(env)
    elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1_000
    headers = headers.dup
    timing = "app;dur=#{elapsed.round(1)}"
    headers["server-timing"] = [ headers["server-timing"], timing ].compact.reject(&:empty?).join(", ")
    if elapsed >= 3_000 || (queue_ms && queue_ms >= 1_000)
      log_slow(env, status, elapsed, queue_ms, samples)
    end
    [ status, headers, body ]
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  private

  def log_slow(env, status, elapsed, queue_ms, samples)
    pressure = puma_stats
    Rails.logger.info("[RequestWait] #{JSON.generate(request_id: env['action_dispatch.request_id'], status: status,
      app_ms: elapsed.round(1), proxy_wait_ms: queue_ms, proxy_timestamp_verified: false, puma: pressure, queries: samples)}")
    log_contention(pressure) if pressure && pressure.fetch("backlog", 0).to_i >= 5
  rescue StandardError
    # Diagnostics must not change response delivery.
    nil
  end

  # Once a minute during real congestion, capture only code locations, never
  # locals, SQL, request fields or user identities. No monitoring thread/DB work.
  def log_contention(pressure)
    return unless @contention_lock.try_lock
    begin
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return if now - @last_contention_sample < 60
      @last_contention_sample = now
      threads = Thread.list.first(24).map do |thread|
        frames = thread.backtrace_locations.to_a.first(8).map do |location|
          { file: File.basename(location.path.to_s), line: location.lineno, method: location.base_label.to_s.first(80) }
        end
        { name: thread.name.to_s.first(64), status: thread.status, frames: frames }
      end
      Rails.logger.info("[RuntimeContention] #{JSON.generate(puma: pressure,
        gc: GC.stat.slice(:heap_live_slots, :heap_allocated_pages, :total_allocated_objects, :time), threads: threads)}")
    ensure
      @contention_lock.unlock
    end
  end

  def query_kind(payload)
    # Inspect only a bounded prefix; never retain query text or binds.
    sql = payload[:sql].to_s[0, 2_048]
    return "shop_schedules" if payload[:name].to_s == "Shop Pluck" && sql.include?("opening_hours_json")
    return "shop_ranking" if sql.include?("confirmed_on_sort")
    return "nearby_candidates" if sql.include?("latitude") && sql.include?("longitude") && !sql.include?("opening_hours_json")
    return "shop_hydration" if sql.include?("opening_hours_json") && sql.include?("shops")
    table = sql.match(/FROM\s+["`]?([a-z_]+)["`]?/i)&.[](1)
    %w[shops reviews shop_business_hour_windows articles affiliate_ads active_storage_attachments active_storage_blobs solid_cache_entries seo_page_settings].include?(table) ? table : "other"
  end

  def proxy_wait_ms(env, now)
    raw = env["HTTP_X_REQUEST_START"] || env["HTTP_X_QUEUE_START"]
    return unless raw.to_s.match?(/\A(?:t=)?\d+(?:\.\d+)?\z/)
    value = raw.to_s.delete_prefix("t=").to_f
    seconds = value > 1e15 ? value / 1e6 : value > 1e12 ? value / 1e3 : value
    elapsed = (now - seconds) * 1_000
    elapsed.round(1) if elapsed.between?(0, 120_000)
  end

  def puma_stats
    return unless defined?(Puma) && Puma.respond_to?(:stats)
    JSON.parse(Puma.stats.to_s).slice("backlog", "running", "pool_capacity", "max_threads", "busy_threads")
  rescue StandardError
    nil
  end
end
