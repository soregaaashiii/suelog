require "test_helper"

class RegularDayHoursTest < ActiveSupport::TestCase
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
  end

  test "regular-day flags remove only the selected special overrides on save" do
    shop = Shop.create!(name: "曜日設定", genre: "カフェ", address: "大阪市北区梅田1-1", last_confirmed_on: Date.current, smoking_area: :all_smoking, smoking_type: :both_ok, opening_hours_text: "月 11:00-14:00\n祝日 通常の曜日と同じ\n祝後 通常の曜日と同じ",
      holiday_hours_text: "祝日 09:00-10:00\n祝前 18:00-23:00\n祝後 08:00-09:00",
      opening_hours_json: { monday: { open: "11:00", close: "14:00" }, holiday: { open: "09:00", close: "10:00" }, post_holiday: { closed: true } })
    shop.reload
    assert_equal "祝前 18:00-23:00", shop.holiday_hours_text
    assert shop.opening_hours_data.key?("monday")
    assert_not shop.opening_hours_data.key?("holiday")
    assert_not shop.opening_hours_data.key?("post_holiday")
    assert_equal %w[祝日 祝後], OpeningHoursParser.regular_day_labels(shop.opening_hours_text)
  end

  test "regular holidays use actual weekday hours and closing days in status and projections" do
    shop = Shop.new(opening_hours_text: "日 11:00-14:00\n祝日 通常の曜日と同じ", holiday_hours_text: "祝前 18:00-23:00",
      opening_hours_json: { sunday: { open: "11:00", close: "14:00" }, monday: { closed: true } }, smoking_hours_text: "日 11:00-14:00")
    shop.define_singleton_method(:holiday_today?) { true }
    travel_to Time.zone.local(2026, 12, 27, 12) do
      assert shop.open_now?
      assert shop.smoking_now?
      assert_equal 14, shop.today_closing_time.hour
      assert ShopBusinessHoursProjection.open_at?(shop, Time.current)
    end
    travel_to Time.zone.local(2026, 12, 28, 12) do
      assert_not shop.open_now?
      assert_not ShopBusinessHoursProjection.open_at?(shop, Time.current)
    end
  end

  test "regular opening hours keep explicit holiday smoking restrictions" do
    shop = Shop.new(opening_hours_text: "日 11:00-14:00\n祝日 通常の曜日と同じ（喫煙可：終日禁煙）", smoking_hours_text: "日 11:00-14:00\n祝日 喫煙不可")
    shop.define_singleton_method(:holiday_today?) { true }
    travel_to Time.zone.local(2026, 12, 27, 12) do
      assert shop.open_now?
      assert_not shop.smoking_now?
    end
  end
end
