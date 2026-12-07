require "test_helper"

class ShopOpeningStatusTest < ActiveSupport::TestCase
  test "deduplicates identical schedules while preserving midnight breaks and missing hours" do
    schedules = [
      { "opening_hours_json" => {}, "opening_hours_text" => "月 11:30-15:00, 17:00-23:30" },
      { "opening_hours_json" => {}, "opening_hours_text" => "月 17:00-02:00" },
      { "opening_hours_json" => { "monday" => { "open" => "11:30", "close" => "23:30", "break_enabled" => true, "break_start" => "15:00", "break_end" => "17:00" } } },
      { "opening_hours_json" => { "monday" => { "closed" => true } } },
      { "opening_hours_json" => {}, "holiday_hours_text" => "12:00-18:00" },
      { "opening_hours_json" => {} }
    ]
    %w[01:00 11:29 11:30 14:59 15:00 16:59 17:00 23:30].each do |clock|
      travel_to Time.zone.parse("2026-11-16 #{clock}") do
        evaluator = ShopOpeningStatus.new
        schedules.each do |attributes|
          row = ShopOpeningStatus::COLUMNS.index_with { |key| attributes[key] }
          shop = Shop.instantiate(row)
          3.times { assert_equal shop.open_now?, evaluator.for_row(row) }
          3.times { assert_equal shop.open_now?, evaluator.for_shop(shop) }
        end
        assert_equal schedules.size, evaluator.instance_variable_get(:@statuses).size
      end
    end
  end

  test "request scopes do not keep an opening status after data or time changes" do
    shop = Shop.new(opening_hours_text: "月 11:00-15:00")
    travel_to Time.zone.parse("2026-11-16 14:59") do
      assert ShopOpeningStatus.new.for_shop(shop)
      shop.opening_hours_text = "月 17:00-23:00"
      refute ShopOpeningStatus.new.for_shop(shop)
    end
    shop.opening_hours_text = "月 11:00-15:00"
    travel_to(Time.zone.parse("2026-11-16 15:00")) { refute ShopOpeningStatus.new.for_shop(shop) }
  end
  test "shared minute cache avoids repeated model construction and expires on edits and time boundaries" do
    ShopOpeningStatus::SHARED_CACHE.clear
    original = Shop.method(:instantiate)
    calls = 0
    Shop.define_singleton_method(:instantiate) { |*args, **kwargs| calls += 1; original.call(*args, **kwargs) }
    row = { "opening_hours_json" => {}, "opening_hours_text" => "月 11:00-15:00", "holiday_hours_text" => nil }
    travel_to Time.zone.parse("2026-11-16 14:59:10") do
      4.times { assert ShopOpeningStatus.new.for_row(row) }
      assert_equal 1, calls
      changed = row.merge("opening_hours_text" => "月 17:00-23:00")
      3.times { refute ShopOpeningStatus.new.for_row(changed) }
      assert_equal 2, calls
    end
    travel_to Time.zone.parse("2026-11-16 15:00:00") do
      3.times { refute ShopOpeningStatus.new.for_row(row) }
      assert_equal 3, calls
    end
  ensure
    Shop.define_singleton_method(:instantiate, original) if original
    ShopOpeningStatus::SHARED_CACHE.clear
  end

end
