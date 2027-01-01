require "test_helper"

class ShopDiscoveryControllerTest < ActionDispatch::IntegrationTest
  setup do
    Shop.update_all(approved: false)
    Article.update_all(published: false)
    Rails.cache.clear
    now = Time.current
    Shop.insert_all!((1..12).map do |i|
      { name: "ドトールコーヒーショップ 梅田#{i}店", area: "梅田", address: "大阪府大阪市北区梅田1-1", nearest_station: "大阪駅から100m",
        genre: "居酒屋", approved: true, smoking_area: 1, smoking_type: 0, smoking_unverified: false,
        private_room_type: 3, budget_range: "1000〜1999", opening_hours_json: { "monday" => { "open" => "17:00", "close" => "02:00" } },
        last_confirmed_on: Date.current, created_at: now, updated_at: now }
    end)
    @pages = ShopDiscoveryPages.new
  end

  test "all five page families have correct scoped listings headings and metadata" do
    paths = %w[/umeda/equipment/private-room-izakaya /umeda/hours/late-night /umeda/budget/under-3000 /chains/doutor /areas/osaka/chain/doutor /areas/osaka-kita/equipment/private-room]
    paths.each do |path|
      get path
      assert_response :success
      assert_select "h1", text: @pages.definition(path)[:label]
      assert_select ".result-hit-text", text: "12件ヒット"
      assert_select "link[rel='canonical']"
      assert_select "script[type='application/ld+json']"
    end
    get '/chains/doutor'
    assert_not_includes response.body, 'エリア：ドトール'
    assert_equal 12, @pages.scope(@pages.definition('/chains/doutor')).count
    assert_equal @pages.ids(@pages.definition('/chains/doutor')), @pages.ids(@pages.definition('/areas/osaka/chain/doutor'))
  end

  test "station genre attribute routes use registered data and existing metadata catalog and analysis" do
    Shop.where(approved: true).update_all(private_room_type: 2, all_you_can_drink_type: 2, nearest_station: "天満駅から100m",
      opening_hours_json: { "monday" => { "open" => "11:00", "close" => "02:00" } })
    Rails.cache.clear
    %w[equipment/semi-private-room equipment/all-you-can-drink hours/daytime hours/late-night budget/under-3000].each do |filter|
      path = "/stations/temma/genre/izakaya/#{filter}"
      get path
      assert_response :success
      assert_select "h1", text: /天満駅周辺.*居酒屋/
      assert_select ".result-hit-text", text: "12件ヒット"
      assert_select "link[rel='canonical']"
      assert GeographicPageMetadata.definition(path)
      assert SeoPageCatalog.new.rows.any? { |row| row[:path] == path }
      assert SeoPageSetting.new(path: path, title: "条件別ページ").valid?
    end
    get "/stations/temma/genre/izakaya/equipment/not-real"
    assert_response :not_found
  end

  test "empty new attribute combinations are not expanded into the inventory but direct URLs return 404" do
    path = "/stations/temma/genre/izakaya/equipment/all-you-can-drink"
    pages = ShopDiscoveryPages.new
    assert pages.definition("/areas/osaka-kita/genre/izakaya/equipment/all-you-can-drink")
    assert pages.definitions.none? { |entry| entry[:path].end_with?("/equipment/all-you-can-drink") }
    get path
    assert_response :not_found
  end

  test "each classifier excludes shops outside its condition without excluding them from other pages" do
    budget_ids = @pages.ids(@pages.definition('/umeda/budget/under-3000'))
    Shop.where(id: budget_ids[0]).update_all(budget_range: '3000〜3999')
    Shop.where(id: budget_ids[1]).update_all(opening_hours_json: { "monday" => { "open" => "11:00", "close" => "22:00" } })
    Shop.where(id: budget_ids[2]).update_all(name: '独立した喫茶店')
    Shop.where(id: budget_ids[3]).update_all(smoking_area: 2)
    Shop.where(id: budget_ids[4]).update_all(on_hold: true)
    assert_equal 9, @pages.scope(@pages.definition('/umeda/budget/under-3000')).count
    assert_equal 9, @pages.scope(@pages.definition('/umeda/hours/late-night')).count
    assert_equal 9, @pages.scope(@pages.definition('/chains/doutor')).count
    assert_equal 10, @pages.scope(@pages.definition('/umeda/equipment/private-room-izakaya')).count
  end

  test "duplicate chains canonicalize and sitemap and hub link only indexable pages" do
    get '/areas/osaka/chain/doutor'
    assert_select "meta[name='robots'][content='noindex,follow']"
    assert_select "link[rel='canonical'][href='https://suelog.jp/chains/doutor']"
    get '/chains/doutor'
    assert_select "meta[name='robots'][content='index,follow']"
    get '/sitemaps/pages.xml'
    assert_includes response.body, 'https://suelog.jp/chains/doutor'
    assert_not_includes response.body, 'https://suelog.jp/areas/osaka/chain/doutor'
    get '/areas'
    assert_select "a[href='/chains/doutor']"
    get '/chains/not-a-brand'
    assert_response :not_found
  end

  test "cached counts never leak unapproved changed or unrelated shops into results" do
    entry = @pages.definition('/umeda/equipment/private-room-izakaya')
    assert_equal 12, @pages.ids(entry).size
    Shop.where(id: @pages.ids(entry).first).update_all(approved: false)
    Shop.where(id: @pages.ids(entry)[1]).update_all(private_room_type: 1)
    Shop.where(id: @pages.ids(entry)[2]).update_all(address: '東京都新宿区', area: '東京', nearest_station: '新宿駅')
    get entry[:path]
    assert_response :success
    assert_select ".result-hit-text", text: "9件ヒット"
    assert_select "meta[name='robots'][content='noindex,follow']"
    definition = GeographicPageMetadata.definition(entry[:path])
    assert_equal entry[:label], GeographicPageMetadata.generated(**definition, count: 9)[:heading]
    assert SeoPageSetting.new(path: entry[:path], title: '個室の条件一覧').valid?
    assert SeoPageCatalog.new.rows.any? { |row| row[:path] == entry[:path] }
  end
end
