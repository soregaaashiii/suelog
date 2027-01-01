require "test_helper"

class ListingScalarRowTest < ActiveSupport::TestCase
  test "scalar views preserve ranking fields schedules and every sort mode" do
    columns = %w[id confirmed_on_sort non_smoking_priority created_at_rank_text opening_hours_json opening_hours_text holiday_hours_text]
    index = columns.each_with_index.to_h.freeze
    statistics = {}
    random = Random.new(72)
    values = Array.new(1600) do |i|
      statistics[i + 1] = { "avg_rating" => i % 5, "reviews_count" => i % 3, "high_rating_count" => i % 4, "comment_count" => i % 2 } if i.even?
      [ i + 1, i % 8, i % 2, "2026-12-#{(i % 28 + 1).to_s.rjust(2, '0')} 12:34:56.123456", {}, "11:00-23:00", nil ]
    end.shuffle(random: random)
    old = values.map { |row| HomeController::ListingRankedShop.new(columns.zip(row).to_h.merge(statistics.fetch(row[0], {}))) }
    current = values.map { |row| ListingScalarRow.new(row, index, statistics) }
    openings = values.to_h { |row| [ row[0], row[0].odd? ] }
    recommendation = Object.new
    recommendation.define_singleton_method(:for) { |row| row.id % 7 + row[:comment_count].to_i }
    HomeController::SORT_OPTIONS.each do |sort|
      ordering = ShopListingOrder.new(sort, recommendation: recommendation)
      assert_equal ordering.sort(old, open_now_map: openings).map(&:id), ordering.sort(current, open_now_map: openings).map(&:id), sort
      [ 0, 30, 300, 1590 ].each do |offset|
        expected, skipped_old = ordering.window_candidates(old, offset: offset, per: 30)
        actual, skipped_new = ordering.window_candidates(current, offset: offset, per: 30)
        assert_equal skipped_old, skipped_new
        assert_equal expected.map(&:id), actual.map(&:id)
      end
    end
    row = current.first
    assert_equal columns.zip(values.first).to_h.merge(statistics.fetch(row.id, {})), row.attributes
    assert_nil row[:missing]
    refute row.attributes.key?("created_at_sort"), "sorting does not mutate shared adapter columns"
  end
end
