require "test_helper"

class ListingRankedShopTest < ActiveSupport::TestCase
  test "lazy timestamp suffix matches legacy SQL including null fractional and boundary dates" do
    connection = Shop.connection
    [nil, "2026-12-31 23:59:59.999999", "2000-01-01 00:00:00", "1999-12-31 23:59:59", "2026-12-30 12:34:56"].each do |text|
      literal = connection.quote(text)
      legacy = connection.select_value("SELECT COALESCE(CAST(REPLACE(REPLACE(REPLACE(SUBSTR(CAST(#{literal} AS VARCHAR), 1, 19), '-', ''), ' ', ''), ':', '') AS BIGINT), 0)")
      row = HomeController::ListingRankedShop.new({ "id" => 1, "created_at_rank_text" => text })
      refute row.attributes.key?("created_at_sort"), "non-boundary candidates do not convert this suffix"
      assert_equal legacy.to_i, row[:created_at_sort]
      assert row.attributes.key?("created_at_sort"), "boundary candidates memoize the exact key"
      assert_equal legacy.to_i, row["created_at_sort"]
    end
  end

  test "legacy SQL-computed keys and other fields remain unchanged" do
    row = HomeController::ListingRankedShop.new({ "id" => 7, "created_at_sort" => 123, "avg_rating" => 4.5 })
    assert_equal 7, row.id
    assert_equal 123, row[:created_at_sort]
    assert_equal 4.5, row[:avg_rating]
    assert_nil row[:missing]
  end
end
