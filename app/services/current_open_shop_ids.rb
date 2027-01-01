# frozen_string_literal: true

require "digest"
require "json"
require "set"

# The normalized-window query depends only on minute and visible DB contents.
# Cache hits are gated by the complete current MVCC snapshot, not updated_at,
# a delayed counter, or an assumed TTL. Any committed write conservatively misses.
class CurrentOpenShopIds
  CACHE = ActiveSupport::Cache::MemoryStore.new(size: 8.megabytes)
  META = {
    "snapshot" => "pg_current_snapshot()::text",
    "server_started" => "pg_postmaster_start_time()::text",
    "database_name" => "current_database()::text",
    "database_user" => "current_user::text",
    "schemas" => "current_schemas(true)::text",
    "server_address" => "inet_server_addr()::text",
    "server_port" => "inet_server_port()::text"
  }.freeze
  META_SQL = META.map { |name, expression| "#{expression} AS #{name}" }.join(", ").freeze

  STATS_LOCK = Mutex.new
  @stats = Hash.new(0)
  @reported_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def self.record(kind)
    report = STATS_LOCK.synchronize do
      @stats[kind] += 1
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      next unless now - @reported_at >= 60
      values, @stats = @stats, Hash.new(0)
      @reported_at = now
      values
    end
    Rails.logger.info("[OpenWindowCache] #{report.to_json}") if report
  rescue StandardError
    nil # Operational logging must not affect a lookup.
  end

  def self.fetch(now: Time.zone.now, connection: ShopBusinessHourWindow.connection)
    new(now, connection).fetch
  end

  def initialize(now, connection)
    @now, @connection = now, connection
    day, minute = now.wday, now.hour * 60 + now.min
    table = connection.quote_table_name(ShopBusinessHourWindow.table_name)
    @query = "SELECT DISTINCT shop_id FROM #{table} WHERE weekday = #{Integer(day)} AND opens_at_minute <= #{Integer(minute)} AND closes_at_minute > #{Integer(minute)}"
    @context = [Time.zone.name, now.to_date.iso8601, day, minute]
  end

  def fetch
    # Own uncommitted writes need the ordinary query. SQLite keeps its old path.
    return ordinary unless @connection.adapter_name == "PostgreSQL" && @connection.open_transactions.zero?
    @connection.uncached { at_snapshot }
  end

  private

  def at_snapshot
    metadata = @connection.select_one("SELECT #{META_SQL}, pg_current_xact_id_if_assigned()::text AS own_xid, current_setting('transaction_isolation') AS isolation, row_security_active('shop_business_hour_windows'::regclass) AS row_security", "Open window snapshot")
    return ordinary if metadata["own_xid"] || metadata["isolation"] != "read committed" || [true, "t"].include?(metadata["row_security"])
    if (ids = CACHE.read(key(metadata)))
      self.class.record(:hit)
      return ids.to_set
    end
    # This second statement can see a newer snapshot. Cache the returned data
    # ONLY under that statement's snapshot; never under the earlier probe key.
    result = @connection.select_one("SELECT #{META_SQL}, pg_current_xact_id_if_assigned()::text AS own_xid, COALESCE((SELECT json_agg(shop_id) FROM (#{@query}) visible_windows), '[]'::json)::text AS shop_ids", "Open windows at snapshot")
    self.class.record(:load)
    ids = JSON.parse(result.fetch("shop_ids"))
    CACHE.write(key(result), ids, expires_in: [60 - @now.sec, 1].max.seconds) unless result["own_xid"]
    ids.to_set # A new request-owned Set; callers cannot mutate the shared array.
  end

  def ordinary
    @connection.select_values(@query, "Current open windows").map(&:to_i).to_set
  end

  def key(metadata)
    identity = @connection.pool.db_config.configuration_hash.values_at(:host, :port)
    fingerprint = Digest::SHA256.hexdigest(JSON.generate([identity, @query, @context, META.keys.map { |name| metadata.fetch(name) }]))
    "current-open-windows/v1/#{fingerprint}"
  end
end
