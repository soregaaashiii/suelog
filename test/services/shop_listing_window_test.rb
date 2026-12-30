require "test_helper"

class ShopListingWindowTest < ActiveSupport::TestCase
  test "every requested page equals full sorting including open status ties and ranking signals" do
    records = Array.new(1201) do |i|
      HomeController::ListingRankedShop.new({ "id" => i + 1, "confirmed_on_sort" => i % 9,
        "avg_rating" => (i % 5).to_f, "reviews_count" => i % 7, "created_at_sort" => i % 13,
        "non_smoking_priority" => i % 2, "high_rating_count" => i % 4, "comment_count" => i % 3 })
    end.shuffle(random: Random.new(42))
    open_map = records.to_h { |row| [row.id, row.id % 3 == 0] }
    recommendation = Object.new
    recommendation.define_singleton_method(:for) { |row| row.id % 5 }
    HomeController::SORT_OPTIONS.each do |sort|
      ordering = ShopListingOrder.new(sort, recommendation: recommendation)
      full = ordering.sort(records, open_now_map: open_map)
      [0, 30, 300, 1100, 1200, 1300].each do |offset|
        selected, skipped = ordering.window_candidates(records, offset: offset, per: 30)
        actual = ordering.sort(selected, open_now_map: open_map, limit: offset - skipped + 30).slice(offset - skipped, 30) || []
        assert_equal (full.slice(offset, 30) || []).map(&:id), actual.map(&:id), "#{sort} offset #{offset}"
      end
    end
  end

  test "complete ties remain while earlier distinct groups need no schedule reads" do
    records = Array.new(15001) do |i|
      HomeController::ListingRankedShop.new({ "id" => i + 1, "confirmed_on_sort" => 15001 - i })
    end
    ordering = ShopListingOrder.new("recommended")
    selected, skipped = ordering.window_candidates(records, offset: 14220, per: 30)
    assert_equal 14220, skipped
    assert_equal 30, selected.size
    records.each { |row| row.attributes["confirmed_on_sort"] = 0 }
    selected, skipped = ordering.window_candidates(records, offset: 14220, per: 30)
    assert_equal 0, skipped
    assert_equal records.size, selected.size
  end
end
