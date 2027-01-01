require "test_helper"

class SeoCompoundMasterTest < ActionDispatch::IntegrationTest
  setup do
    Shop.update_all(approved: false, on_hold: false)
    Rails.cache.clear
  end

  test "compound routes render all conditions and publish only distinct eligible sets" do
    seed(12, genre: "居酒屋", smoking_type: 0)
    seed(8, genre: "居酒屋", smoking_type: 1)
    seed(10, genre: "カフェ", smoking_type: 0)
    path = "/areas/suita/genre/izakaya/smoking/paper"
    get path
    assert_response :success
    assert_select "h1", text: /吹田市.*紙タバコ対応.*居酒屋/
    assert_select ".result-hit-text", text: "12件ヒット"
    assert_select "meta[name='robots'][content='index,follow']"
    assert_select "link[rel='canonical'][href='https://suelog.jp#{path}']"
    assert_select ".geo-comparison tbody tr", count: 10
    assert_select ".geo-comparison", text: /未登録/
    get "/areas/suita/genre/izakaya"
    assert_select "a[href='#{path}']"
    get "/sitemaps/geographic-facets.xml"
    assert_includes response.body, path
    get "/stations/esaka/genre/izakaya/smoking/paper"
    assert_response :success
    get "/areas/suita/genre/invalid/smoking/paper"
    assert_response :not_found
    get "/areas/suita/genre/izakaya/smoking/invalid"
    assert_response :not_found
  end

  test "nationwide reviewed master membership powers stable pages and genre facets without writes" do
    ids = seed(12, address: "東京都新宿区西新宿1-1", nearest_station: "新宿駅", genre: "ビストロ")
    seed(8, address: "東京都新宿区西新宿1-2", nearest_station: "新宿駅", genre: "カフェ")
    area = AreaNode.create!(key: "seo-test-tokyo", name: "新宿区", kind: "municipality", active: true)
    station = AreaNode.create!(key: "seo-test-station", name: "新宿駅", kind: "station", active: true)
    genre = GenreNode.create!(key: "seo-test-bistro", name: "ビストロ", active: true)
    [area, station].each do |node|
      AreaClosure.create!(ancestor_id: node.id, descendant_id: node.id)
      Shop.where(approved: true).pluck(:id).each { |id| ShopAreaMembership.create!(shop_id: id, area_node_id: node.id, source: "manual") }
    end
    GenreClosure.create!(ancestor_id: genre.id, descendant_id: genre.id)
    ids.each { |id| ShopGenreMembership.create!(shop_id: id, genre_node_id: genre.id, source: "manual") }
    Rails.cache.clear
    before = [AreaNode.count, GenreNode.count, ShopAreaMembership.count, ShopGenreMembership.count]
    path = "/areas/municipality-#{area.id}"
    get path
    assert_response :success
    assert_select "h1", text: "新宿区で喫煙できる店"
    assert_select ".result-hit-text", text: "20件ヒット"
    get "#{path}/genre/genre-#{genre.id}"
    assert_response :success
    assert_select "h1", text: "新宿区で喫煙できるビストロ"
    assert_select ".result-hit-text", text: "12件ヒット"
    Shop.where(id: ids).update_all(all_you_can_drink_type: 2, private_room_type: 2)
    Rails.cache.clear
    attribute = "/stations/station-#{station.id}/genre/genre-#{genre.id}/equipment/all-you-can-drink"
    get attribute
    assert_response :success
    assert_select "h1", text: /新宿駅周辺.*ビストロ/
    assert_select ".result-hit-text", text: "12件ヒット"
    assert_select "meta[name='robots'][content='noindex,follow']"
    assert_equal "near_parent", SeoPageCatalog.new.rows.find { |row| row[:path] == attribute }[:reason]
    get "/stations/station-#{station.id}"
    assert_response :success
    assert_select "h1", text: "新宿駅周辺で喫煙できる店"
    get "/areas"
    assert_select "a[href='#{path}']"
    assert_equal before, [AreaNode.count, GenreNode.count, ShopAreaMembership.count, ShopGenreMembership.count]
  end

  private

  def seed(count, **values)
    now = Time.current
    Shop.insert_all!(Array.new(count) { |i| { name: "SEO店舗#{Shop.count}-#{i}", address: "大阪府吹田市江坂町1-1", nearest_station: "江坂駅から100m", genre: "居酒屋", approved: true, on_hold: false, rejected: false, smoking_unverified: false, smoking_area: 1, smoking_type: 0, created_at: now, updated_at: now }.merge(values) }).rows.flatten
  end
end
