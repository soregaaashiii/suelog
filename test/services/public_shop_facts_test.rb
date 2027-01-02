require "test_helper"

class PublicShopFactsTest < ActiveSupport::TestCase
  test "location uses registered nationwide municipality without guessing Osaka from a shop name" do
    shop = Shop.new(name: "梅田食堂", address: "東京都新宿区西新宿1-1", area: "梅田")
    assert_equal "東京都", PublicShopFacts.prefecture(shop)
    assert_equal "東京都新宿区", PublicShopFacts.location(shop)
    assert_nil PublicShopFacts.location(Shop.new)
    assert_equal "新大阪駅", PublicShopFacts.location(Shop.new(nearest_station: "新大阪駅から100m"))
  end

  test "unknown room and time limited smoking is not a blanket permission or prohibition" do
    shop = Shop.new(smoking_area: :all_smoking, smoking_unverified: false)
    assert_equal true, PublicShopFacts.smoking_allowed(shop)
    shop.smoking_unverified = true
    assert_nil PublicShopFacts.smoking_allowed(shop)
    shop.smoking_unverified = false
    shop.smoking_area = :separated
    assert_nil PublicShopFacts.smoking_allowed(shop)
    shop.smoking_area = :all_smoking
    shop.smoking_hours_text = "15時以降のみ"
    assert_nil PublicShopFacts.smoking_allowed(shop)
    shop.smoking_hours_text = nil
    shop.public_store_details = "ランチは禁煙、夜のみ喫煙可"
    assert_nil PublicShopFacts.smoking_allowed(shop)
    shop.on_hold = true
    shop.hold_reason = "became_non_smoking"
    assert_equal false, PublicShopFacts.smoking_allowed(shop)
  end

  test "explicit hours retain breaks overnight hours and unknown periods" do
    shop = Shop.new(opening_hours_json: {
      "monday" => { "open" => "11:00", "close" => "21:00", "break_enabled" => true, "break_start" => "14:00", "break_end" => "17:00" },
      "tuesday" => { "open" => "18:00", "close" => "01:00" },
      "wednesday" => { "closed" => true, "open" => "11:00", "close" => "21:00" },
      "thursday" => { "open" => "11:00", "close" => "不明" }
    })
    assert_equal [["11:00", "14:00"], ["17:00", "21:00"], ["18:00", "01:00"]],
      PublicShopFacts.opening_specifications(shop).map { |row| row.values_at("opens", "closes") }
    assert_empty PublicShopFacts.opening_specifications(Shop.new)
    shop.opening_hours_data["monday"]["break_enabled"] = false
    assert_equal "21:00", PublicShopFacts.opening_specifications(shop).first.fetch("closes")
  end
end
