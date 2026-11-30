require "test_helper"

class PublicNavigationPerformanceTest < ActiveSupport::TestCase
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
