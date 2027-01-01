require "test_helper"

class CurrentOpenShopIdsTest < ActiveSupport::TestCase
  setup { CurrentOpenShopIds::CACHE.clear }
  teardown { CurrentOpenShopIds::CACHE.clear }

  class Connection
    attr_reader :queries, :pool
    attr_accessor :snapshots, :result_ids, :open_transactions, :own_xid, :isolation, :row_security, :metadata_overrides, :load_own_xid
    def initialize(snapshots:, result_ids:)
      @snapshots, @result_ids, @queries, @open_transactions = snapshots, result_ids, [], 0
      config = Struct.new(:configuration_hash).new({ host: "local-verification", port: 5432 })
      @pool = Struct.new(:db_config).new(config)
      @isolation, @row_security = "read committed", false
    end
    def uncached = yield
    def adapter_name = "PostgreSQL"
    def quote_table_name(name) = %Q{"#{name}"}
    def select_one(sql, _label)
      @queries << sql
      row = CurrentOpenShopIds::META.keys.index_with { |key| key == "snapshot" ? @snapshots.shift : key }
      row.merge("own_xid" => (sql.include?("json_agg") ? @load_own_xid : @own_xid), "isolation" => @isolation, "row_security" => @row_security, "shop_ids" => @result_ids.to_json).merge(@metadata_overrides || {})
    end
    def select_values(sql, _label)
      @queries << sql
      @result_ids
    end
  end

  test "unchanged snapshots share the exact result and caller mutation is isolated" do
    connection = Connection.new(snapshots: %w[a a a], result_ids: [3, 7])
    now = Time.zone.parse("2027-01-01 12:00:00")
    first = CurrentOpenShopIds.fetch(now: now, connection: connection)
    first << 999
    assert_equal [3, 7].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    assert_equal 1, connection.queries.count { |sql| sql.include?("json_agg") }
    assert_equal 3, connection.queries.size
  end

  test "a commit between probe and load is cached under the load snapshot only" do
    connection = Connection.new(snapshots: %w[old new new old old], result_ids: [8])
    now = Time.zone.parse("2027-01-01 12:00:00")
    assert_equal [8].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    connection.result_ids = [9]
    assert_equal [8].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    assert_equal [9].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    assert_equal 2, connection.queries.count { |sql| sql.include?("json_agg") }
  end

  test "minute boundaries and explicit transactions do not reuse results" do
    connection = Connection.new(snapshots: %w[a a a a], result_ids: [1])
    now = Time.zone.parse("2027-01-01 12:00:59")
    assert_equal [1].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    connection.result_ids = [2]
    assert_equal [2].to_set, CurrentOpenShopIds.fetch(now: now + 1.second, connection: connection)
    connection.open_transactions = 1
    connection.result_ids = [3]
    assert_equal [3].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    assert_equal 2, connection.queries.count { |sql| sql.include?("json_agg") }
  end

  test "own assigned transaction IDs bypass shared results" do
    connection = Connection.new(snapshots: %w[a a a], result_ids: [1])
    now = Time.zone.parse("2027-01-01 12:00:00")
    assert_equal [1].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    connection.own_xid = "123"
    connection.result_ids = [9]
    assert_equal [9].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    assert_equal 1, connection.queries.count { |sql| sql.include?("json_agg") }
  end

  test "stronger raw isolation or row security always uses the ordinary query" do
    now = Time.zone.parse("2027-01-01 12:00:00")
    [[:isolation, "serializable"], [:row_security, true]].each do |field, value|
      CurrentOpenShopIds::CACHE.clear
      connection = Connection.new(snapshots: %w[a a a], result_ids: [1])
      CurrentOpenShopIds.fetch(now: now, connection: connection)
      connection.public_send("#{field}=", value)
      connection.result_ids = [9]
      assert_equal [9].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
      assert_equal 1, connection.queries.count { |sql| sql.include?("json_agg") }
    end
  end

  test "server identity changes prevent reuse even with the same snapshot text" do
    connection = Connection.new(snapshots: %w[a a a a], result_ids: [1])
    now = Time.zone.parse("2027-01-01 12:00:00")
    assert_equal [1].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    connection.result_ids = [2]
    connection.metadata_overrides = { "server_started" => "restarted" }
    assert_equal [2].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    assert_equal 2, connection.queries.count { |sql| sql.include?("json_agg") }
  end

  test "writes appearing after the probe are not placed in the shared cache" do
    connection = Connection.new(snapshots: %w[a a a a], result_ids: [9])
    now = Time.zone.parse("2027-01-01 12:00:00")
    connection.load_own_xid = "123"
    assert_equal [9].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    connection.load_own_xid, connection.result_ids = nil, [1]
    assert_equal [1].to_set, CurrentOpenShopIds.fetch(now: now, connection: connection)
    assert_equal 2, connection.queries.count { |sql| sql.include?("json_agg") }
  end

  test "empty cached results are valid hits" do
    connection = Connection.new(snapshots: %w[a a a], result_ids: [])
    now = Time.zone.parse("2027-01-01 12:00:00")
    2.times { assert_empty CurrentOpenShopIds.fetch(now: now, connection: connection) }
    assert_equal 1, connection.queries.count { |sql| sql.include?("json_agg") }
  end
end
