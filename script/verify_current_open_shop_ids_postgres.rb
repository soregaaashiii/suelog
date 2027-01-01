# Run only against the explicitly supplied, disposable local PostgreSQL socket.
# Example: RAILS_ENV=test SUELOG_OPEN_IDS_TEST_SOCKET=/tmp/... bin/rails runner script/verify_current_open_shop_ids_postgres.rb
raise "test environment required" unless Rails.env.test?
socket = ENV.fetch("SUELOG_OPEN_IDS_TEST_SOCKET")
raise "disposable local socket required" unless socket.start_with?("/tmp/suelog-open-ids-")
class OpeningCacheVerificationRecord < ActiveRecord::Base
  self.abstract_class = true
end
OpeningCacheVerificationRecord.establish_connection(adapter: "postgresql", host: socket,
  port: 55439, database: "suelog_open_ids_test", username: "suelog_test", pool: 3)
CurrentOpenShopIds::CACHE.clear
pool = OpeningCacheVerificationRecord.connection_pool
begin
pool.with_connection do |connection|
  connection.execute("CREATE TABLE shop_business_hour_windows (shop_id bigint NOT NULL, weekday integer NOT NULL, opens_at_minute integer NOT NULL, closes_at_minute integer NOT NULL)")
  connection.execute("INSERT INTO shop_business_hour_windows VALUES (1,5,600,780),(1,5,600,780),(2,5,720,840),(3,6,600,780)")
  checks = 0
  verify = ->(expected, now) do
    actual = CurrentOpenShopIds.fetch(now: now, connection: connection)
    raise "expected #{expected}, got #{actual.to_a.sort}" unless actual == expected.to_set
    checks += 1
  end
  now = Time.zone.parse("2027-01-01 12:00:00")
  statements = []
  capture = ->(_name, _start, _finish, _id, payload) { statements << payload[:sql] if payload[:sql].include?("json_agg") }
  ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
    3.times { verify.call([1,2], now) }
  end
  raise "warm reads must use one payload load" unless statements.size == 1
  # Exercise the caller's SQL query cache as well as cross-connection commits.
  connection.cache do
    verify.call([1,2], now)
    Thread.new do
      pool.with_connection { |writer| writer.execute("UPDATE shop_business_hour_windows SET closes_at_minute=720 WHERE shop_id=1") }
    end.value
    verify.call([2], now)
    Thread.new do
      pool.with_connection { |writer| writer.execute("DELETE FROM shop_business_hour_windows WHERE shop_id=2") }
    end.value
    verify.call([], now)
    Thread.new do
      pool.with_connection { |writer| writer.execute("INSERT INTO shop_business_hour_windows VALUES (7,5,720,721)") }
    end.value
    verify.call([7], now)
  end
  verify.call([], now + 1.minute)
  connection.transaction do
    connection.execute("INSERT INTO shop_business_hour_windows VALUES (8,5,0,1440)")
    verify.call([7,8], now)
    raise ActiveRecord::Rollback
  end
  verify.call([7], now)
  connection.execute("BEGIN")
  begin
    connection.execute("DELETE FROM shop_business_hour_windows WHERE shop_id=7")
    verify.call([], now) # Raw SQL transaction also has an assigned own xid.
  ensure
    connection.execute("ROLLBACK")
  end
  verify.call([7], now)
  verify.call([3], Time.zone.parse("2027-01-02 12:00:00"))
  CurrentOpenShopIds::CACHE.clear
  original_select = connection.method(:select_one)
  inserted_between_reads = false
  connection.define_singleton_method(:select_one) do |sql, *args, **kwargs|
    if args.first == "Open windows at snapshot" && !inserted_between_reads
      inserted_between_reads = true
      Thread.new { pool.with_connection { |writer| writer.execute("INSERT INTO shop_business_hour_windows VALUES (9,5,0,1440)") } }.value
    end
    original_select.call(sql, *args, **kwargs)
  end
  begin
    late_loads = []
    capture_late = ->(_n, _s, _f, _id, payload) { late_loads << payload[:sql] if payload[:sql].include?("json_agg") }
    ActiveSupport::Notifications.subscribed(capture_late, "sql.active_record") do
      2.times { verify.call([7,9], now) }
    end
    raise "newer snapshot must be used as the cache key" unless late_loads.size == 1
  ensure
    connection.define_singleton_method(:select_one, original_select)
  end
  connection.execute("BEGIN ISOLATION LEVEL SERIALIZABLE")
  begin
    serializable_queries = []
    capture_serializable = ->(_n, _s, _f, _id, payload) { serializable_queries << payload[:sql] }
    ActiveSupport::Notifications.subscribed(capture_serializable, "sql.active_record") { verify.call([7,9], now) }
    raise "serializable reads must not skip the table query" unless serializable_queries.any? { |sql| sql.start_with?("SELECT DISTINCT shop_id") }
  ensure
    connection.execute("ROLLBACK")
  end
  puts "PostgreSQL verification: #{checks} checks passed; warm payload loads=1; cross-connection insert/update/delete, minute/day transitions, query-cache isolation and own writes verified."
end
ensure
  OpeningCacheVerificationRecord.connection_pool.disconnect! if defined?(OpeningCacheVerificationRecord)
  CurrentOpenShopIds::CACHE.clear
end
