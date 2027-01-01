require "test_helper"

class ShopDiscoveryConditionsTest < ActiveSupport::TestCase
  test "chain names match brands at the start and exclude incidental mentions" do
    ["ドトールコーヒーショップ なかもず駅前店", "ドトール梅田店", "ドトール コーヒーショップ 江坂店"].each do |name|
      assert_equal "doutor", ShopDiscoveryConditions.chain(name: name)
    end
    ["ドトール好きの喫茶店", "喫茶店（ドトールの隣）", "ドトール風カフェ"].each { |name| assert_nil ShopDiscoveryConditions.chain(name: name) }
  end

  test "budget uses the upper limit and rejects lower limits unknown and mixed higher budgets" do
    ["～￥999", "1,000～1,999", "２０００〜３０００円", "3000円以下"].each { |value| assert ShopDiscoveryConditions.budget_upper(value) <= 3000 }
    [nil, "不明", "3000円〜", "3000円以上", "要相談", "3000"].each { |value| assert_nil ShopDiscoveryConditions.budget_upper(value) }
    assert_equal 3999, ShopDiscoveryConditions.budget_upper("昼 1000〜1999\n夜 3000〜3999")
  end

  test "late night handles overnight early morning breaks closed and unknown schedules" do
    build = ->(values) { { opening_hours_json: { "monday" => values } } }
    assert ShopDiscoveryConditions.late_night?(build.call("open" => "17:00", "close" => "01:00"))
    assert ShopDiscoveryConditions.late_night?(build.call("open" => "00:00", "close" => "03:00"))
    assert ShopDiscoveryConditions.late_night?(build.call("open" => "11:00", "close" => "25:00"))
    assert_not ShopDiscoveryConditions.late_night?(build.call("open" => "11:00", "close" => "00:00"))
    assert_not ShopDiscoveryConditions.late_night?(build.call("open" => "06:00", "close" => "22:00"))
    assert_not ShopDiscoveryConditions.late_night?(build.call("open" => "17:00", "close" => "02:00", "closed" => true))
    assert_not ShopDiscoveryConditions.late_night?(build.call("open" => "10:00", "close" => "08:00", "break_enabled" => true, "break_start" => "23:00", "break_end" => "06:00"))
    assert_not ShopDiscoveryConditions.late_night?(opening_hours_json: {}, opening_hours_text: "不明")
  end

  test "registered daytime and amenities never infer unknown facilities or daytime drinking" do
    row = { smoking_area: 1, smoking_type: 0, private_room_type: 2, all_you_can_drink_type: 2,
      opening_hours_json: { "monday" => { "open" => "10:00", "close" => "16:00" } } }
    assert_includes ShopDiscoveryConditions.keys(row), "equipment/semi-private-room"
    assert_includes ShopDiscoveryConditions.keys(row), "equipment/all-you-can-drink"
    assert_includes ShopDiscoveryConditions.keys(row), "hours/daytime"
    assert ShopDiscoveryConditions.daytime?(row.merge(opening_hours_json: { "monday" => { "open" => "17:00", "close" => "13:00" } }))
    assert_not_includes ShopDiscoveryConditions.keys(row.merge(all_you_can_drink_type: 0)), "equipment/all-you-can-drink"
    assert_not ShopDiscoveryConditions.daytime?(row.merge(opening_hours_json: { "monday" => { "open" => "10:00", "close" => "19:00", "break_enabled" => true, "break_start" => "11:00", "break_end" => "15:00" } }))
  end

  test "private room does not imply smoking inside the room and known nonsmoking is excluded" do
    row = { genre: "居酒屋", private_room_type: "full_private_room", smoking_area: "all_smoking", smoking_type: "both_ok" }
    assert_includes ShopDiscoveryConditions.keys(row), "equipment/private-room-izakaya"
    assert_empty ShopDiscoveryConditions.keys(row.merge(smoking_area: "unknown"))
    assert_not_includes ShopDiscoveryConditions.keys(row.merge(genre: "カフェ")), "equipment/private-room-izakaya"
  end
end
