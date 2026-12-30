require "test_helper"

class PublicNavigationPerformanceTest < ActiveSupport::TestCase
  test "broad approved rankings can use a covering index without table payload reads" do
    connection = Shop.connection
    index = connection.indexes(:shops).find { |entry| entry.name == "idx_shops_public_rank_cover" }
    assert index
    scope = Shop.approved.select(:id, :on_hold, :last_confirmed_on, :created_at)
    if connection.adapter_name == "SQLite"
      plan = connection.execute("EXPLAIN QUERY PLAN #{scope.to_sql}").to_a.to_s
      assert_includes plan, "COVERING INDEX idx_shops_public_rank_cover"
    end
  end

  test "coordinate bounds and open-hour lookup have dedicated indexes" do
    connection = Shop.connection
    assert connection.indexes(:shops).any? { |entry| entry.name == "idx_shops_public_coordinate_bounds" }
    assert connection.indexes(:shop_business_hour_windows).any? { |entry| entry.name == "idx_shop_hours_weekday_range_shop" }
    if connection.adapter_name == "SQLite"
      geo = Shop.approved.from("shops INDEXED BY idx_shops_public_coordinate_bounds").where.not(latitude: nil).where.not(longitude: nil).where(latitude: 34.6..34.7, longitude: 135.4..135.5).select(:id, :genre)
      plan = connection.execute("EXPLAIN QUERY PLAN #{geo.to_sql}").to_a.to_s
      assert_includes plan, "idx_shops_public_coordinate_bounds"
      hours = ShopBusinessHourWindow.where(weekday: 4).where("opens_at_minute <= 300 AND closes_at_minute > 300").select(:shop_id).distinct
      plan = connection.execute("EXPLAIN QUERY PLAN #{hours.to_sql}").to_a.to_s
      assert_includes plan, "COVERING INDEX idx_shop_hours_weekday_range_shop"
    end
  end

  test "daily visitor and recent popularity queries can use dedicated indexes" do
    skip unless PageView.connection.adapter_name == "SQLite"
    conn = PageView.connection
    daily = PageView.where(shop_id: 42, path: "/shops/42", ip_hash: "visitor", created_at: Time.current.all_day)
    recent = PageView.where(is_bot: [false, nil], created_at: 30.days.ago..Time.current).group(:shop_id).select(:shop_id)
    daily_plan = conn.execute("EXPLAIN QUERY PLAN #{daily.to_sql}").to_a.to_s
    recent_plan = conn.execute("EXPLAIN QUERY PLAN #{recent.to_sql}").to_a.to_s
    assert_includes daily_plan, "idx_page_views_shop_daily_identity"
    assert_includes recent_plan, "idx_page_views_recent_shop"
  end
end
