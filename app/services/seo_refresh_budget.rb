# frozen_string_literal: true

require "json"

# Cooperatively schedule only the refresh thread's SQL. Foreground requests
# neither subscribe to this budget nor wait on a refresh-owned mutex.
class SeoRefreshBudget
  MAX_PAUSE = 2.0
  POLL = 0.05
  MAX_RECOVERY_PAUSE = 0.5
  CPU_SLICE = 0.02
  CPU_RECOVERY = 0.01
  BACKGROUND_LOCK = Mutex.new

  # Serialize only optional in-process aggregate schedulers. Public requests
  # never acquire this lock; a busy scheduler tries again on its next tick.
  def self.exclusive
    locked = BACKGROUND_LOCK.try_lock
    return :busy unless locked
    yield
  ensure
    BACKGROUND_LOCK.unlock if locked
  end

  def self.checkpoint
    Thread.current[:seo_refresh_budget]&.checkpoint
  end

  def self.run(**options)
    budget = new(**options)
    previous = Thread.current[:seo_refresh_budget]
    Thread.current[:seo_refresh_budget] = budget
    subscriber = ActiveSupport::Notifications.monotonic_subscribe("sql.active_record") do |_name, started, finished, _id, payload|
      next unless Thread.current[:seo_refresh_budget].equal?(budget)
      next if payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:exception]
      budget.after_query(finished - started)
    end
    yield
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
    Thread.current[:seo_refresh_budget] = previous
    budget&.report
  end

  def initialize(pressure: -> { defined?(Puma) ? JSON.parse(Puma.stats) : {} },
    sleeper: ->(seconds) { sleep seconds }, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @pressure, @sleeper, @clock = pressure, sleeper, clock
    @queries = 0
    @sql_seconds = @pause_seconds = @max_sql_seconds = 0.0
    @queue_yields = @peak_backlog = 0
    @cpu_yields = 0
    @last_checkpoint = @clock.call
  end

  # Bound uninterrupted Ruby/serialization work as well as SQL batches. Only
  # the refresh thread sleeps; readers never take a lock or join this budget.
  def checkpoint
    now = @clock.call
    return if now - @last_checkpoint < CPU_SLICE
    @last_checkpoint = now
    state = pressure
    if foreground_active?(state) || state.fetch("backlog", 0).to_i.positive?
      @cpu_yields += 1
      pause(CPU_RECOVERY)
    end
  end

  def after_query(seconds)
    @queries += 1
    @sql_seconds += seconds
    @max_sql_seconds = [@max_sql_seconds, seconds].max
    state = pressure
    @peak_backlog = [@peak_backlog, state.fetch("backlog", 0).to_i].max
    # Even without a queue, give active foreground readers time between batches.
    recovery = foreground_active?(state) ? [seconds, MAX_RECOVERY_PAUSE].min : 0.0
    started = @clock.call
    pause(recovery) if recovery.positive?
    loop do
      queued = state.fetch("backlog", 0).to_i.positive?
      full = state.fetch("running", 0).to_i.positive? && state.fetch("pool_capacity", 1).to_i.zero?
      break unless queued || full
      remaining = MAX_PAUSE - (@clock.call - started)
      break unless remaining.positive?
      @queue_yields += 1
      pause([POLL, remaining].min)
      state = pressure
      @peak_backlog = [@peak_backlog, state.fetch("backlog", 0).to_i].max
    end
  end

  def report
    Rails.logger.info("[SeoRefreshBudget] #{ { queries: @queries, sql_ms: (@sql_seconds * 1000).round(1), max_sql_ms: (@max_sql_seconds * 1000).round(1), pause_ms: (@pause_seconds * 1000).round(1), queue_yields: @queue_yields, cpu_yields: @cpu_yields, peak_backlog: @peak_backlog }.to_json}")
  end

  private

  def foreground_active?(state)
    state.fetch("pool_capacity", 1).to_i < state.fetch("max_threads", state.fetch("running", 0)).to_i
  end

  def pause(seconds)
    started = @clock.call
    @sleeper.call(seconds)
    @pause_seconds += @clock.call - started
  end

  def pressure
    state = @pressure.call
    state.is_a?(Hash) ? state : {}
  rescue JSON::ParserError, TypeError, NoMethodError
    {} # Unknown pressure must never prevent a refresh or change its contents.
  end
end
