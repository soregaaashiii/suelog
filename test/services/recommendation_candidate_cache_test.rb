require "test_helper"

class RecommendationCandidateCacheTest < ActiveSupport::TestCase
  setup { RecommendationCandidateCache.clear! }
  teardown { RecommendationCandidateCache.clear! }

  class Connection
    attr_accessor :adapter_name, :open_transactions, :snapshots, :overrides, :result, :on_read, :metadata_error, :data_error
    attr_reader :queries
    def initialize
      @adapter_name, @open_transactions = "PostgreSQL", 0
      @snapshots, @overrides, @queries = [ "a" ], {}, []
      @result = ActiveRecord::Result.new(%w[id genre_matches smoking_matches last_confirmed_on created_at latitude longitude],
        [ [ 1, true, false, "2027-01-01", 1_799_000_000.0, 34.6, 135.5 ] ])
    end
    def uncached = yield
    def select_one(sql, _name)
      @queries << :metadata
      raise ActiveRecord::StatementInvalid, "unavailable" if metadata_error
      value = RecommendationCandidateCache::META.to_h { |key, _| [ key, "identity" ] }
      value.merge("snapshot" => snapshots.size > 1 ? snapshots.shift : snapshots.first,
        "own_xid" => nil, "isolation" => "read committed", "row_security" => false).merge(overrides)
    end
    def select_all(sql)
      @queries << :data
      on_read&.call
      raise ActiveRecord::StatementInvalid, "data failure" if data_error
      result
    end
  end

  def fetch(connection, sql: "same query", context: [ 34.6, 135.5 ])
    RecommendationCandidateCache.fetch(sql, context: context, connection: connection) do |result|
      columns = result.columns.each_with_index.to_h.freeze
      result.rows.map { |values| ShopsController::GeocodedRecommendationRow.new(values, 0.1, columns) }
    end
  end

  test "identical live snapshots share deeply immutable rows with one probe and no payload SQL" do
    connection = Connection.new
    first = fetch(connection)
    assert_same first, fetch(connection)
    assert_equal [ :metadata, :data, :metadata, :metadata ], connection.queries
    assert first.frozen?
    assert first.first.frozen?
    assert first.first.values.frozen?
    assert first.first.columns.frozen?
    assert_raises(FrozenError) { first.first.values[3].replace("changed") }
  end

  test "committed writes and server identity changes miss immediately" do
    connection = Connection.new
    fetch(connection)
    [ { "snapshot" => "b" }, { "database_name" => "other" }, { "server_started" => "restart" },
      { "schemas" => "other schema" }, { "database_user" => "other role" } ].each do |change|
      connection.overrides = change
      refute_same fetch(Connection.new), fetch(connection)
    end
    assert_equal 6, connection.queries.count(:data)
  end

  test "a write during the query never stores newer data under the older token" do
    connection = Connection.new
    connection.snapshots = %w[a b a a]
    first = fetch(connection)
    refute_same first, fetch(connection)
    assert_equal 2, connection.queries.count(:data)
  end

  test "query and origin context participate in identity" do
    connection = Connection.new
    first = fetch(connection)
    refute_same first, fetch(connection, sql: "different query")
    refute_same first, fetch(connection, context: [ 34.6, -179.0 ])
    assert_equal 3, connection.queries.count(:data)
  end

  test "transactions unknown metadata row security and stronger isolation never reuse" do
    [ { "own_xid" => "123" }, { "row_security" => true }, { "row_security" => "t" },
      { "row_security" => nil }, { "isolation" => "serializable" }, { "snapshot" => nil } ].each do |override|
      connection = Connection.new
      connection.overrides = override
      2.times { fetch(connection) }
      assert_equal 2, connection.queries.count(:data), override.inspect
    end
    connection = Connection.new
    connection.open_transactions = 1
    2.times { fetch(connection) }
    assert_equal [ :data, :data ], connection.queries
    connection.adapter_name = "SQLite"
    connection.open_transactions = 0
    connection.queries.clear
    2.times { fetch(connection) }
    assert_equal [ :data, :data ], connection.queries
  end

  test "unavailable metadata falls back but data errors retain original failure behavior" do
    connection = Connection.new
    connection.metadata_error = true
    assert_equal 1, fetch(connection).first.fetch("id")
    connection.metadata_error = false
    connection.data_error = true
    assert_raises(ActiveRecord::StatementInvalid) { fetch(connection) }
    connection.data_error = false
    assert_equal 1, fetch(connection).first.fetch("id")
  end

  test "empty results are valid cache hits and oversized entries are not retained" do
    connection = Connection.new
    connection.result = ActiveRecord::Result.new(%w[id latitude longitude], [])
    assert_empty fetch(connection)
    assert_empty fetch(connection)
    assert_equal 1, connection.queries.count(:data)
    RecommendationCandidateCache.clear!
    connection = Connection.new
    connection.result.rows.first[3] = "x" * (RecommendationCandidateCache::MAX_BYTES + 1)
    2.times { fetch(connection) }
    assert_equal 2, connection.queries.count(:data)
    assert_operator RecommendationCandidateCache.instance_variable_get(:@bytes), :<=, RecommendationCandidateCache::MAX_BYTES
  end

  test "payload SQL never holds the shared cache lock or blocks unrelated requests" do
    entered, release = Queue.new, Queue.new
    connection = Connection.new
    connection.on_read = -> { entered << true; release.pop }
    worker = Thread.new { fetch(connection) }
    Timeout.timeout(2) { entered.pop }
    assert_equal 1, Timeout.timeout(2) { fetch(Connection.new, sql: "another query").first.fetch("id") }
    release << true
    assert_equal 1, worker.value.first.fetch("id")
  ensure
    release << true if release
    worker&.join(2)
  end

  test "least recently used entries are evicted within the memory budget" do
    connection = Connection.new
    connection.result.rows.first[3] = "x" * 3.megabytes
    first = fetch(connection, sql: "one")
    fetch(connection, sql: "two")
    assert_same first, fetch(connection, sql: "one")
    fetch(connection, sql: "three")
    assert_equal 3, connection.queries.count(:data)
    fetch(connection, sql: "two")
    assert_equal 4, connection.queries.count(:data)
    assert_operator RecommendationCandidateCache.instance_variable_get(:@bytes), :<=, RecommendationCandidateCache::MAX_BYTES
  end

  test "retention expiry triggers a fresh read even at an unchanged snapshot" do
    connection = Connection.new
    first = fetch(connection)
    RecommendationCandidateCache.instance_variable_get(:@entries).each_value { |entry| entry[:expires_at] = 0 }
    refute_same first, fetch(connection)
    assert_equal 2, connection.queries.count(:data)
  end
end
