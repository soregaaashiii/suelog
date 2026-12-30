# frozen_string_literal: true

require "json"

# No DB access, request parameters, user identifiers or extra worker threads.
# app measures Rack time, not DNS/TLS. Proxy timestamps are optional and unverified.
class RequestWaitDiagnostics
  def initialize(app)
    @app = app
  end

  def call(env)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    queue_ms = proxy_wait_ms(env, Time.now.to_f)
    status, headers, body = @app.call(env)
    elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1_000
    headers = headers.dup
    timing = "app;dur=#{elapsed.round(1)}"
    headers["server-timing"] = [headers["server-timing"], timing].compact.reject(&:empty?).join(", ")
    if elapsed >= 3_000 || (queue_ms && queue_ms >= 1_000)
      log_slow(env, status, elapsed, queue_ms)
    end
    [status, headers, body]
  end

  private

  def log_slow(env, status, elapsed, queue_ms)
    Rails.logger.info("[RequestWait] #{JSON.generate(request_id: env['action_dispatch.request_id'], status: status,
      app_ms: elapsed.round(1), proxy_wait_ms: queue_ms, proxy_timestamp_verified: false, puma: puma_stats)}")
  rescue StandardError
    # Diagnostics must not change response delivery.
    nil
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
