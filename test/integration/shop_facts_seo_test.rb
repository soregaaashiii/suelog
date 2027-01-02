require "test_helper"

class ShopFactsSeoTest < ActionDispatch::IntegrationTest
  test "nationwide metadata and structured facts remain safe and reflect uncertainty" do
    shop = Shop.new(name: "梅田食堂</script><script>alert(1)</script>", genre: "居酒屋", address: "東京都新宿区西新宿1-1", nearest_station: "新宿駅",
      approved: true, smoking_area: :all_smoking, smoking_unverified: true, budget_range: "3000〜3999", opening_hours_json: {})
    shop.save!(validate: false)
    get shop_path(shop), headers: { "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }
    assert_response :success
    assert_select "title", text: /東京都新宿区/
    assert_select "title", text: /大阪/, count: 0
    assert_select "script", text: "alert(1)", count: 0
    data = css_select('script[type="application/ld+json"]').map { |node| JSON.parse(node.text) }
    restaurant = data.find { |row| row["@type"] == "Restaurant" }
    assert_equal "東京都", restaurant.dig("address", "addressRegion")
    assert_equal shop.name, restaurant["name"]
    assert_not restaurant.key?("smokingAllowed")
    assert_equal "3000〜3999", restaurant["priceRange"]
  end
end
