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
end
