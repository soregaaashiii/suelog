require "test_helper"

class SeoSnapshotLockRecoveryTest < ActiveSupport::TestCase
  test "normal background refresh never attempts connection recovery" do
    connection = Object.new
    connection.define_singleton_method(:select_value) { |_| false }
    connection.define_singleton_method(:select_all) { |_| flunk "background recovery is forbidden" }
    assert_equal false, SeoSnapshot.send(:acquire_database_lock, connection, wait: false)
  end

  test "an available required refresh lock never inspects other connections" do
    connection = Object.new
    connection.define_singleton_method(:select_value) { |_| true }
    connection.define_singleton_method(:select_all) { |_| flunk "available lock needs no recovery" }
    assert_equal true, SeoSnapshot.send(:acquire_database_lock, connection, wait: true)
  end

  test "a deployment can proceed while an old runtime owns its separate lock" do
    sql = []
    connection = Object.new
    connection.define_singleton_method(:select_value) { |query| sql << query; query.include?("774239106") }
    connection.define_singleton_method(:select_all) { |_| raise "must not inspect or cancel the runtime owner" }
    assert_equal true, SeoSnapshot.send(:acquire_database_lock, connection, wait: true, lock_id: SeoSnapshot::DATABASE_LOCKS.fetch(:deploy))
    assert_equal false, SeoSnapshot.send(:acquire_database_lock, connection, wait: false)
    assert_equal [ "SELECT pg_try_advisory_lock(774239106)", "SELECT pg_try_advisory_lock(774239105)" ], sql
  end

  test "refresh chooses and releases exactly its own lock and remains read only" do
    pool = ActiveRecord::Base.connection_pool
    original_pool = pool.method(:with_connection)
    original_build = SeoSnapshot.method(:build)
    original_publish = SeoSnapshot.method(:publish)
    previous_directory = Thread.current[:seo_snapshot_directory]
    directory = Dir.mktmpdir("seo-lock-test")
    Thread.current[:seo_snapshot_directory] = Pathname(directory)
    [ false, true ].each do |required|
      sql = []
      connection = Object.new
      connection.define_singleton_method(:adapter_name) { "PostgreSQL" }
      connection.define_singleton_method(:select_value) { |query| sql << query; true }
      connection.define_singleton_method(:execute) { |query| sql << query }
      connection.define_singleton_method(:transaction) { |**_options, &block| block.call }
      pool.define_singleton_method(:with_connection) { |*_, **_options, &block| block.call(connection) }
      SeoSnapshot.define_singleton_method(:build) { |**_options| :complete_generation }
      published = nil
      SeoSnapshot.define_singleton_method(:publish) { |value| published = value }
      assert_equal true, SeoSnapshot.refresh!(required: required)
      lock = required ? 774239106 : 774239105
      assert_includes sql, "SELECT pg_try_advisory_lock(#{lock})"
      assert_includes sql, "SELECT pg_advisory_unlock(#{lock})"
      assert_includes sql, "SET TRANSACTION READ ONLY"
      assert_includes sql, "SET LOCAL statement_timeout = '5s'"
      assert_equal :complete_generation, published
    end
  ensure
    pool.define_singleton_method(:with_connection, original_pool) if original_pool
    SeoSnapshot.define_singleton_method(:build, original_build) if original_build
    SeoSnapshot.define_singleton_method(:publish, original_publish) if original_publish
    Thread.current[:seo_snapshot_directory] = previous_directory
    FileUtils.remove_entry(directory) if directory
  end

  test "stalled recovery remains restricted to the requested lock and the existing idle bound" do
    queries = []
    connection = Object.new
    connection.define_singleton_method(:select_all) { |sql| queries << sql; [] }
    assert_equal 0, SeoSnapshotLockRecovery.recover(connection, lock_id: 774239106)
    assert_includes queries.first, "l.objid = 774239106"
    refute_includes queries.first, "l.objid = 774239105"
    assert_includes queries.first, "a.state = 'idle in transaction'"
    assert_includes queries.first, "INTERVAL '15 minutes'"
    assert_includes queries.first, "a.usename = current_user"
  end

  test "unknown lock IDs cannot reach SQL or recovery" do
    connection = Object.new
    connection.define_singleton_method(:select_value) { |_| raise "unexpected SQL" }
    assert_raises(ArgumentError) { SeoSnapshot.send(:acquire_database_lock, connection, wait: true, lock_id: "1 OR TRUE") }
    assert_raises(ArgumentError) { SeoSnapshotLockRecovery.recover(connection, lock_id: 123) }
  end
end
