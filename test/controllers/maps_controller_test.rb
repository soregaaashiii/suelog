require "test_helper"

class MapsControllerTest < ActionDispatch::IntegrationTest
  test "advanced smoking rules are included in paper search with time notes" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "時間別マップ", address: "大阪市北区梅田", genre: "居酒屋", last_confirmed_on: Date.current,
      smoking_area: :all_smoking, smoking_type: :electronic_only, smoking_area_2: :all_smoking, smoking_type_2: :paper_only,
      latitude: 34.7025, longitude: 135.4959, approved: true,
      opening_hours_text: "月 16:00-04:00", smoking_condition_schedules: {
        "primary" => { "mode" => "business" }, "secondary" => { "mode" => "custom", "hours_text" => "22:00-04:00" }
      })
    travel_to Time.zone.parse("2026-10-26 21:00") do
      get map_url(format: :json), params: { south: 34.70, west: 135.49, north: 34.71, east: 135.50, smoking_type: "paper_only" }
      assert_response :success
      entry = response.parsed_body.fetch("shops").find { |row| row["id"] == shop.id }
      assert entry
      badges = response.parsed_body.fetch("badges").fetch(entry.fetch("smoking_badge_key"))
      assert_includes badges, "22:00-04:00"
      assert_includes badges, "加熱式のみ"
      refute_includes badges, "紙・加熱式OK"
      get root_path, params: { smoking_type: "paper_only" }
      assert_response :success
      assert_includes response.body, "時間別マップ"
    end
  end

  test "map uses home search fields with one area picker and an explicit search button" do
    get map_url, params: { q: "カフェ", smoking_area: "all_smoking" }
    assert_response :success
    assert_select "form#map-search-form[data-controller='keyword-search']" do
      assert_select "select[name='smoking_area'] option[selected][value='all_smoking']"
      assert_select "select[name='smoking_type']"
      assert_select "[data-controller='area-picker']", count: 1
      assert_select "input#map-area-id[name='area_id'][type='hidden']"
      assert_select "input#map-station[name='station'][type='hidden']"
      assert_select "[data-controller='genre-picker']", count: 1
      assert_select "input[name='q'][value='カフェ']"
      assert_select "input[type='submit'][value='検索']"
    end
    assert_select "input#map-open-now-only[checked]"
  end

  test "map keyword search uses the same fields and normalization as home" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "新鮮や！", address: "大阪市浪速区", nearest_station: "近鉄日本橋", genre: "居酒屋",
      public_store_details: "窓際テーブル", approved: true, smoking_area: :all_smoking, smoking_type: :both_ok,
      latitude: 34.70, longitude: 135.49, last_confirmed_on: Date.current)
    ["新鮮や！｜近鉄日本橋", "新鮮や 近鉄日本橋", "窓際テーブル"].each do |keyword|
      get map_url(format: :json), params: { south: 34.69, west: 135.48, north: 34.71, east: 135.50, q: keyword }
      assert_response :success
      assert_includes response.parsed_body.fetch("shops").map { |row| row["id"] }, shop.id
      get root_url, params: { q: keyword }
      assert_response :success
      assert_includes response.body, "新鮮や！"
    end
  end

  test "area bounds include descendant memberships without duplicate shops or private shops" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    parent = AreaNode.create!(key: "map:parent", name: "地域", kind: "major")
    child = AreaNode.create!(key: "map:child", name: "駅", kind: "station")
    AreaLink.create!(parent: parent, child: child)
    Areas::Graph.rebuild!
    shop = Shop.create!(name: "範囲確認", address: "東京都", genre: "カフェ", approved: true,
      last_confirmed_on: Date.current, latitude: 35.5, longitude: 139.5, smoking_area: :all_smoking, smoking_type: :both_ok)
    [parent, child].each { |node| ShopAreaMembership.create!(shop: shop, area_node: node, source: "manual") }
    get map_url(format: :json), params: { area_bounds: "1", area_id: parent.id }
    assert_response :success
    assert_equal({ "south" => 35.5, "west" => 139.5, "north" => 35.5, "east" => 139.5 }, response.parsed_body.fetch("bounds"))
    nearby = Shop.create!(name: "範囲確認の周辺店", address: "東京都", genre: "カフェ", approved: true,
      last_confirmed_on: Date.current, latitude: 35.51, longitude: 139.51, smoking_area: :all_smoking, smoking_type: :both_ok)
    Shop.create!(name: "別ジャンルの周辺店", address: "東京都", genre: "居酒屋", approved: true,
      last_confirmed_on: Date.current, latitude: 35.52, longitude: 139.52, smoking_area: :all_smoking, smoking_type: :both_ok)
    Shop.create!(name: "範囲外のカフェ", address: "東京都", genre: "カフェ", approved: true,
      last_confirmed_on: Date.current, latitude: 36.5, longitude: 140.5, smoking_area: :all_smoking, smoking_type: :both_ok)
    get map_url(format: :json), params: { area_id: parent.id, station: "この駅以外も表示", area: "別のエリア",
      genre: "カフェ", smoking_area: "all_smoking", south: 35.4, west: 139.4, north: 35.6, east: 139.6 }
    assert_response :success
    assert_equal [nearby.id, shop.id], response.parsed_body.fetch("shops").map { |row| row["id"] }
    shop.update!(approved: false)
    get map_url(format: :json), params: { area_bounds: "1", area_id: parent.id }
    assert_nil response.parsed_body.fetch("bounds")
  end

  test "selected area location does not disappear when smoking filters have no results" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    node = AreaNode.create!(key: "map:non-smoking-station", name: "駅", kind: "station")
    Areas::Graph.rebuild!
    shop = Shop.create!(name: "禁煙の位置確認", address: "東京都", genre: "カフェ", approved: false, on_hold: true, hold_reason: "was_non_smoking",
      last_confirmed_on: Date.current, latitude: 35.5, longitude: 139.5, smoking_area: :unknown, smoking_type: :unknown)
    ShopAreaMembership.create!(shop: shop, area_node: node, source: "manual")
    get map_url(format: :json), params: { area_bounds: "1", area_id: node.id,
      smoking_area: "all_smoking", smoking_type: "paper_only", q: "一致しない", open_now_only: "1" }
    assert_response :success
    assert_equal "station", response.parsed_body.fetch("kind")
    assert_equal 35.5, response.parsed_body.fetch("bounds").fetch("south")
  end

  test "should get index" do
    get map_url
    assert_response :success
  end

  test "affiliate clicks target path renders map page with conversion seo" do
    get map_affiliate_clicks_url

    assert_response :success
    assert_select "title", text: "大阪で喫煙できる店を地図検索｜電話・ルート・空席確認【吸えログ】"
    assert_select "meta[name='description'][content*='電話・ルート・食べログ']"
    assert_select "link[rel='canonical'][href='#{map_url}']"
    assert_select "h1", text: "大阪で喫煙できる店を地図から探す"
  end

  test "map payload includes phone map and booking click paths" do
    shop = Shop.create!(
      name: "喫煙カフェ テスト",
      address: "大阪府大阪市北区梅田1-1-1",
      area: "梅田",
      nearest_station: "梅田",
      genre: "カフェ",
      smoking_area: :all_smoking,
      smoking_type: :both_ok,
      last_confirmed_on: Date.current,
      approved: true,
      phone: "06-1111-2222",
      latitude: 34.7025,
      longitude: 135.4959,
      tabelog_url: "https://example.com/tabelog"
    )

    get map_url(format: :json), params: { south: 34.70, west: 135.49, north: 34.71, east: 135.50 }
    assert_response :success
    payload = response.parsed_body.fetch("shops").find { |entry| entry["id"] == shop.id }
    assert_includes payload.fetch("phone_url"), "kind=phone_click"
    assert_includes payload.fetch("booking_url"), "/affiliate_clicks?token="
    assert_equal "食べログで見る", payload["booking_label"]
    assert_includes payload.fetch("map_url"), "kind=map_click"

  end
  test "booking visibility is loaded once for an entire map response and changes apply next request" do
    Shop.update_all(approved: false)
    now = Time.current
    Shop.insert_all!(Array.new(20) { |i| { name: "軽量マップ#{i}", address: "大阪市", approved: true, latitude: 34.704,
      longitude: 135.494, tabelog_url: "https://tabelog.com/test/#{i}", created_at: now, updated_at: now } })
    bounds = { south: 34.70, west: 135.49, north: 34.71, east: 135.50 }
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] }, "sql.active_record") do
      get map_url(format: :json), params: bounds
    end
    assert_response :success
    assert_equal 20, response.parsed_body["shops"].size
    assert_equal 1, queries.count { |sql| sql.include?('FROM "booking_provider_settings"') }
    assert response.parsed_body["shops"].all? { |row| row["booking_url"].present? }
    BookingProviderSetting.find_or_initialize_by(provider: "all").update!(hidden: true)
    get map_url(format: :json), params: bounds
    assert response.parsed_body["shops"].all? { |row| row["booking_url"].nil? }
  end

  test "HTML defers shop data and JSON requires a valid bounded viewport" do
    get map_url
    assert_response :success
    assert_includes response.body, "let allShops = [];"
    get map_url(format: :json)
    assert_response :unprocessable_entity
    get map_url(format: :json), params: { south: "NaN", west: 135, north: 35, east: 136 }
    assert_response :unprocessable_entity
  end

  test "bounds and filters exclude other shops and retain custom genres" do
    shop = Shop.create!(name: "範囲内カフェ", address: "大阪市", genre: "その他", genre_other: "レコードバー・ダーツバー", smoking_area: :all_smoking, smoking_type: :both_ok, last_confirmed_on: Date.current, approved: true, latitude: 34.705, longitude: 135.495)
    bounds = { south: 34.70, west: 135.49, north: 34.71, east: 135.50 }
    get map_url(format: :json), params: bounds.merge(genre: "ダーツバー", smoking_area: "all_smoking")
    assert_equal [shop.id], response.parsed_body["shops"].map { |entry| entry["id"] }
    get map_url(format: :json), params: bounds.merge(genre: "カフェ")
    assert_equal 0, response.parsed_body["total"]
    get map_url(format: :json), params: bounds.merge(west: 135.51, east: 135.52)
    refute_includes response.parsed_body["shops"].map { |entry| entry["id"] }, shop.id
    get map_url(format: :json), params: bounds.merge(open_now_only: "1")
    assert response.parsed_body["shops"].all? { |entry| entry["open_now"] }
  end

  test "wide views return every shop individually without a 350 shop cutoff" do
    rows = 351.times.map { |i| { name: "集約#{i}", address: "大阪市", approved: true, latitude: 34.704, longitude: 135.494, last_confirmed_on: Date.current, created_at: Time.current, updated_at: Time.current } }
    Shop.insert_all!(rows)
    get map_url(format: :json), params: { south: 34.70, west: 135.49, north: 34.71, east: 135.50 }
    assert_response :success
    data = response.parsed_body
    assert_empty data["clusters"]
    assert_equal data["total"], data["shops"].size
    assert_equal data["shops"].size, data["shops"].map { |shop| shop["id"] }.uniq.size
    assert_operator data["total"], :>=, 351
  end

  test "broad view transfers cluster counts instead of every detailed shop without losing any store" do
    Shop.update_all(approved: false)
    now = Time.current
    rows = 500.times.map { |i| { name: "広域#{i}", address: "大阪市", approved: true, latitude: 34.704, longitude: 135.494,
      smoking_type: Shop.smoking_types.fetch(i.even? ? "both_ok" : "electronic_only"), created_at: now, updated_at: now } }
    Shop.insert_all!(rows)
    bounds = { south: 34.70, west: 135.49, north: 34.71, east: 135.50 }
    get map_url(format: :json), params: bounds.merge(zoom: 18)
    assert_response :success
    full = response.parsed_body
    full_bytes = response.body.bytesize
    assert_equal 500, full["shops"].size
    get map_url(format: :json), params: bounds.merge(zoom: 10)
    assert_response :success
    broad = response.parsed_body
    assert_equal 500, broad["total"]
    assert_equal 500, broad["shops"].size + broad["clusters"].sum { |c| c["count"] }
    assert_empty broad["shops"]
    assert_equal full["shops"].first(6), broad["quick_shops"]
    assert_operator response.body.bytesize, :<, full_bytes / 10
    puts "MAP_PAYLOAD_PROFILE full_bytes=#{full_bytes} broad_bytes=#{response.body.bytesize}"
    get map_url(format: :json), params: bounds.merge(zoom: 10, smoking_type: "electronic_only")
    assert_equal 250, response.parsed_body["total"]
    assert_equal 250, response.parsed_body["clusters"].sum { |c| c["count"] }
  end

  test "initial radius excludes shops outside 800m even on wide screens" do
    base = { address: "大阪市", genre: "カフェ", last_confirmed_on: Date.current, approved: true, longitude: 135.4959 }
    near = Shop.create!(base.merge(name: "近い店", latitude: 34.704))
    far = Shop.create!(base.merge(name: "円の外の店", latitude: 34.72))
    get map_url(format: :json), params: { south:34.68, west:135.47, north:34.73, east:135.52, center_lat:34.7025, center_lng:135.4959, radius:800 }
    ids = response.parsed_body["shops"].map { |shop| shop["id"] }
    assert_includes ids, near.id
    refute_includes ids, far.id
  end

  test "map uses the same width kana spacing and place variants within bounds" do
    Shop.update_all(approved: false)
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "Ｃａｆｅ・ＢＯＮＤ", address: "大阪市浪速区難波1-1", nearest_station: "なんば駅", genre: "カフェ",
      last_confirmed_on: Date.current, smoking_area: :all_smoking, smoking_type: :both_ok, approved: true, latitude: 34.66, longitude: 135.50)
    bounds = { south: 34.65, west: 135.49, north: 34.67, east: 135.51 }
    get map_url(format: :json), params: bounds.merge(q: "cafebond ナンバ")
    assert_response :success
    assert_equal [shop.id], response.parsed_body.fetch("shops").map { |row| row["id"] }
    get map_url(format: :json), params: bounds.merge(q: "難波 かふぇ")
    assert_equal [shop.id], response.parsed_body.fetch("shops").map { |row| row["id"] }
    get map_url(format: :json), params: bounds.merge(q: "cafebond 梅田")
    assert_empty response.parsed_body.fetch("shops")
    get map_url(format: :json), params: bounds.merge(q: "-")
    assert_empty response.parsed_body.fetch("shops")
    get map_url(format: :json), params: bounds.merge(station: "難波")
    assert_equal [shop.id], response.parsed_body.fetch("shops").map { |row| row["id"] }
    get map_url(format: :json), params: bounds.merge(station: "-")
    assert_equal [shop.id], response.parsed_body.fetch("shops").map { |row| row["id"] }
    refute_includes response.body, "keyword_station_text"
    refute_includes response.body, "keyword_search_text"
  end
  test "map accepts punctuation between store name and station" do
    Shop.update_all(approved: false)
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "立ち寿司ホルモン 新鮮や！", address: "大阪市中央区日本橋1-1", nearest_station: "近鉄日本橋駅", genre: "居酒屋",
      last_confirmed_on: Date.current, smoking_area: :all_smoking, smoking_type: :both_ok, approved: true, latitude: 34.66, longitude: 135.50)
    bounds = { south: 34.65, west: 135.49, north: 34.67, east: 135.51 }
    ["立ち寿司ホルモン 新鮮や！｜近鉄日本橋", "立ち寿司ホルモン 新鮮や 近鉄日本橋", "新鮮や／近鉄日本橋"].each do |q|
      get map_url(format: :json), params: bounds.merge(q: q)
      assert_equal [shop.id], response.parsed_body.fetch("shops").map { |row| row["id"] }
    end
  end

end
