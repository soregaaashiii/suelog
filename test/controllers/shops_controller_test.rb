require "test_helper"
class ShopsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @saved_map_key = ENV["GOOGLE_MAPS_API_KEY"]
    ENV["GOOGLE_MAPS_API_KEY"] = "test-map-embed-key"
  end

  teardown do
    @saved_map_key.nil? ? ENV.delete("GOOGLE_MAPS_API_KEY") : ENV["GOOGLE_MAPS_API_KEY"] = @saved_map_key
  end

  test "legacy shops index redirects permanently to public search" do
    get "/shops"
    assert_response :moved_permanently
    assert_redirected_to "/"
  end
  test "detail renders without fetching import source or normalized search documents" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "軽量表示確認", address: "大阪府大阪市北区梅田1-1", approved: true, nearest_station: "大阪駅", genre: "カフェ", last_confirmed_on: Date.current,
      raw_import_text: "非表示原文" * 10000, smoking_area: :all_smoking, smoking_type: :both_ok)
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] }, "sql.active_record") do
      get shop_path(shop), headers: { "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }
    end
    assert_response :success
    assert_includes response.body, "軽量表示確認"
    selects = queries.select { |sql| sql.match?(/SELECT .*FROM "shops"/m) }
    assert selects.any?
    selects.each do |sql|
      refute_match(/SELECT "shops"\.\*/, sql)
      refute_match(/"shops"\."raw_import_text"/, sql)
    end
  end
  test "detail starts Google map loading early at the saved coordinates and keeps route link" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "地図確認", address: "大阪府大阪市北区梅田1-1", last_confirmed_on: Date.current, approved: true, nearest_station: "大阪駅", genre: "カフェ", smoking_area: :all_smoking, smoking_type: :both_ok)
    shop.update_columns(latitude: 34.7025, longitude: 135.4959)

    get shop_path(shop)
    assert_response :success
    assert_select "#shop-map iframe[loading=eager][title='地図確認の地図']" do |frames|
      uri = URI.parse(frames.first["src"])
      assert_equal "www.google.com", uri.host
      assert_equal "34.7025,135.4959", URI.decode_www_form(uri.query).to_h.fetch("q")
      assert_equal "/maps/embed/v1/place", uri.path
      assert_equal "test-map-embed-key", URI.decode_www_form(uri.query).to_h.fetch("key")
      assert_equal "34.7025,135.4959", URI.decode_www_form(uri.query).to_h.fetch("center")
    end
    assert_select "head link[rel=preconnect][href='https://www.google.com']", count: 1
    assert_select "head link[rel=preconnect][href='https://maps.gstatic.com']", count: 1
    assert_select ".shop-show__mapLink a", text: "ルートを見る"
    refute_includes response.body, "tile.openstreetmap.org"
    refute_includes response.body, "loadLeaflet"
  end

  test "detail falls back to Google address map without coordinates" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "住所地図確認", last_confirmed_on: Date.current, nearest_station: "大阪駅", genre: "カフェ", smoking_area: :all_smoking, smoking_type: :both_ok, address: "大阪府大阪市北区梅田1-1", approved: true)
    get shop_path(shop)
    assert_response :success
    assert_select ".shop-show__map iframe[loading=eager]" do |frames|
      uri = URI.parse(frames.first["src"])
      assert_equal "www.google.com", uri.host
      assert_equal shop.address, URI.decode_www_form(uri.query).to_h.fetch("q")
      assert_equal "/maps/embed/v1/place", uri.path
      assert_not URI.decode_www_form(uri.query).to_h.key?("center")
    end
  end

  test "detail keeps a working Google embed when API key is absent" do
    ENV.delete("GOOGLE_MAPS_API_KEY")
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "キー未設定の確認", address: "大阪府大阪市北区梅田1-1", last_confirmed_on: Date.current, approved: true, genre: "カフェ", smoking_area: :all_smoking, smoking_type: :both_ok)
    get shop_path(shop)
    assert_response :success
    assert_select ".shop-show__map iframe[loading=eager][referrerpolicy='strict-origin-when-cross-origin']" do |frames|
      uri = URI.parse(frames.first["src"])
      assert_equal "www.google.com", uri.host
      assert_equal "/maps", uri.path
      assert_equal "embed", URI.decode_www_form(uri.query).to_h.fetch("output")
    end
  end

end
