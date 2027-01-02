module ShopDiscoveryNavigationHelpers
  def seed_discovery_navigation
    Shop.update_all(approved: false, on_hold: false)
    Article.update_all(published: false)
    now = Time.current
    rows = Array.new(30) do |i|
      attribute = i < 10 || (20...24).cover?(i)
      { name: "導線店舗#{i}", address: "大阪府吹田市江坂町1-1", nearest_station: "江坂駅から100m", genre: i < 20 ? "居酒屋" : "カフェ",
        approved: true, on_hold: false, smoking_unverified: false, smoking_area: 1, smoking_type: 0,
        all_you_can_drink_type: attribute ? 2 : 1, private_room_type: (i < 12 || (20...26).cover?(i)) ? 3 : 1,
        budget_range: (i < 8 || (20...23).cover?(i)) ? "1000〜1999" : "4000〜4999", created_at: now, updated_at: now }
    end
    rows += Array.new(5) do |i|
      rows.first.merge(name: "別地域#{i}", address: "大阪府大阪市北区梅田1-1", nearest_station: "大阪駅から100m")
    end
    Shop.insert_all!(rows)
    Rails.cache.clear
  end
end
