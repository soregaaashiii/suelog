require "test_helper"

class DeferredRecommendationRankTest < ActiveSupport::TestCase
  test "all comparisons and equal-key ordering match the full eager sort" do
    controller = ShopsController.new
    random = Random.new(18)
    8.times do
      rows = Array.new(1000) do |i|
        { "id" => i, "distance" => random.rand(5).to_f, "last_confirmed_on" => [ nil, "2026-12-31", Date.new(2027, 1, 1) ].sample(random: random),
          "created_at" => [ nil, "2026-12-31 23:59:59.999999", "2027-01-01 00:00:00", "2027-01-01 00:00:00.123456" ].sample(random: random) }
      end.shuffle(random: random)
      clicks = rows.to_h { |r| [ r["id"], random.rand(3) ] }
      expected = rows.sort_by do |r|
        [ r["distance"], -clicks[r["id"]], r["last_confirmed_on"].present? ? 0 : 1,
          -controller.send(:recommendation_date_rank, r["last_confirmed_on"]),
          -controller.send(:recommendation_created_at_value, r["created_at"]) ]
      end
      actual = rows.sort_by { |r| controller.send(:popular_geocoded_sort_key, r, clicks) }
      assert_equal expected.map { |r| r["id"] }, actual.map { |r| r["id"] }
    end
  end

  test "distance decides unique candidates without parsing unused date suffixes" do
    owner = Object.new
    owner.define_singleton_method(:parse) { |_| raise "unused suffix was evaluated" }
    records = 1000.times.map do |i|
      [ [ i, DeferredRecommendationRank.new(owner, :parse, i) ], i ]
    end.reverse
    assert_equal (0...6).to_a, records.sort_by(&:first).first(6).map(&:last)
    calls = 0
    owner.define_singleton_method(:parse) { |value| calls += 1; value }
    rank = DeferredRecommendationRank.new(owner, :parse, 0)
    5.times { assert_equal 0, rank.value }
    assert_equal 1, calls
  end
end
