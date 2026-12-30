require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"

class HomeControllerTest < ActionDispatch::IntegrationTest
  include SeoSnapshotTestHelpers
  USER_AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Chrome/138.0 Safari/537.36"

  setup do
    Shop.update_all(approved: false, on_hold: false)
    Article.update_all(published: false)
  end

  test "renders the public home page with unchanged SEO and navigation" do
    insert_shops(shop_attributes(name: "公開店舗"))

    get root_url, headers: request_headers

    assert_response :success
    assert_select "title", "吸えログ in大阪｜大阪で喫煙できる飲食店を探せる"
    assert_select "meta[name='description'][content='大阪で喫煙できる飲食店を探せる吸えログ。席で喫煙可・喫煙所あり・加熱式のみなどの情報を掲載しています。']"
    assert_select "link[rel='canonical'][href='http://www.example.com/']"
    assert_select "meta[name='robots'][content='index,follow']"
    assert_select "script[type='application/ld+json']", count: 0
    assert_select "a[href='#{umeda_path}'][aria-label='梅田の一覧を見る']"
    assert_select "a[href='#{namba_path}'][aria-label='難波の一覧を見る']"
    assert_select ".result-hit-text", text: "1件ヒット"
    assert_select ".shop-card__titleLink", text: "公開店舗"
  end

  test "shows only approved shops that are not on hold" do
    insert_shops(
      shop_attributes(name: "表示対象"),
      shop_attributes(name: "未承認", approved: false),
      shop_attributes(name: "保留中", on_hold: true)
    )

    get root_url, headers: request_headers

    assert_response :success
    assert_select ".result-hit-text", text: "1件ヒット"
    assert_equal [ "表示対象" ], rendered_shop_names
    assert_no_match(/未承認|保留中/, response.body)
  end

  test "preserves every supported shop ordering" do
    now = Time.zone.local(2026, 7, 30, 12, 0, 0)
    ids = insert_shops(
      shop_attributes(name: "評価トップ", created_at: now - 3.hours),
      shop_attributes(name: "口コミトップ", created_at: now - 2.hours),
      shop_attributes(name: "新着トップ", created_at: now - 1.hour)
    )
    insert_reviews(
      *Array.new(3) { review_attributes(shop_id: ids[0], rating: 5) },
      *Array.new(5) { review_attributes(shop_id: ids[1], rating: 4) },
      review_attributes(shop_id: ids[2], rating: 3)
    )

    {
      "recommended" => %w[口コミトップ 評価トップ 新着トップ],
      "rating" => %w[評価トップ 口コミトップ 新着トップ],
      "reviews_count" => %w[口コミトップ 評価トップ 新着トップ],
      "newest" => %w[新着トップ 口コミトップ 評価トップ]
    }.each do |sort, expected|
      get root_url(sort:), headers: request_headers

      assert_response :success
      assert_equal expected, rendered_shop_names, "unexpected #{sort} order"
    end
  end

  test "recommended points prioritize recent access and approved feedback over confirmation date" do
    ids = insert_shops(
      shop_attributes(name: "アクセス人気", last_confirmed_on: Date.new(2020, 1, 1)),
      shop_attributes(name: "高評価コメント"),
      shop_attributes(name: "高評価のみ"),
      shop_attributes(name: "空コメント"),
      shop_attributes(name: "除外アクセス")
    )
    insert_reviews(
      review_attributes(shop_id: ids[1], rating: 5),
      review_attributes(shop_id: ids[2], rating: 4).merge(comment: nil),
      review_attributes(shop_id: ids[3], rating: 1).merge(comment: "   "),
      review_attributes(shop_id: ids[4], rating: 5).merge(approved: false)
    )
    now = Time.current
    views = Array.new(31) { |i| { shop_id: ids[0], path: "/shops/#{ids[0]}", ip_hash: "popular#{i}", is_bot: false, created_at: now, updated_at: now } }
    views += Array.new(50) { |i| { shop_id: ids[4], path: "/shops/#{ids[4]}", ip_hash: "bot#{i}", is_bot: true, created_at: now, updated_at: now } }
    views += Array.new(50) { |i| { shop_id: ids[4], path: "/shops/#{ids[4]}", ip_hash: "old#{i}", is_bot: false, created_at: 40.days.ago, updated_at: now } }
    PageView.insert_all!(views)
    get root_url(sort: "recommended"), headers: request_headers
    assert_response :success
    assert_equal ["アクセス人気", "高評価コメント", "高評価のみ"], rendered_shop_names.first(3)
    get umeda_url(sort: "recommended"), headers: request_headers
    assert_equal ["アクセス人気", "高評価コメント", "高評価のみ"], rendered_shop_names.first(3)
    get root_url(sort: "newest"), headers: request_headers
    assert_not_equal "アクセス人気", rendered_shop_names.first
  end

  test "recommendation access aggregation is a single query regardless of candidate count" do
    insert_shops(*Array.new(60) { |i| shop_attributes(name: "人気集計#{i}") })
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |event|
      sql = event.payload[:sql].to_s
      queries << sql if sql.include?('FROM "page_views"') && sql.include?("COUNT") && sql.include?("GROUP BY")
    end
    get root_url(sort: "recommended"), headers: request_headers
    assert_equal 1, queries.size
    queries.clear
    get root_url(sort: "rating"), headers: request_headers
    assert_empty queries
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  test "keeps the same page size and pagination order" do
    now = Time.zone.local(2026, 7, 30, 12, 0, 0)
    insert_shops(
      *Array.new(31) do |index|
        shop_attributes(
          name: format("新着%02d", index),
          created_at: now - index.minutes
        )
      end
    )

    get root_url(sort: "newest"), headers: request_headers

    assert_response :success
    assert_select ".result-hit-text", text: "31件ヒット"
    assert_equal 30, rendered_shop_names.size
    assert_equal "新着00", rendered_shop_names.first
    assert_equal "新着29", rendered_shop_names.last

    get root_url(sort: "newest", page: 2), headers: request_headers

    assert_response :success
    assert_equal [ "新着30" ], rendered_shop_names
  end

  test "visible reviews reuse ranking aggregates without a second reviews join" do
    id = insert_shops(shop_attributes(name: "集計再利用" )).first
    insert_reviews(review_attributes(shop_id: id, rating: 5))
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] }, "sql.active_record") do
      get root_url, headers: request_headers
    end
    assert_response :success
    assert_equal ["集計再利用"], rendered_shop_names
    assert_equal 1, queries.count { |sql| sql.include?('JOIN "reviews"') }
    get root_url(page: 999), headers: request_headers
    assert_response :not_found
  end

  test "partial recommended selection matches complete sorting across page boundaries" do
    controller = HomeController.new
    records = Array.new(1001) do |i|
      HomeController::ListingRankedShop.new({ "id" => i + 1, "avg_rating" => i % 6, "reviews_count" => i % 8,
        "created_at_sort" => i % 11, "confirmed_on_sort" => i % 3, "non_smoking_priority" => i % 2 })
    end.shuffle(random: Random.new(123))
    open_map = records.to_h { |shop| [shop.id, shop.id.even?] }
    HomeController::SORT_OPTIONS.each do |sort|
      full = controller.send(:sort_shop_records, records, sort, open_map)
      [30, 60, 100, 1000, 1100].each do |limit|
        candidates = ShopListingOrder.new(sort).candidates(records, limit: limit)
        partial = controller.send(:sort_shop_records, candidates, sort, open_map, limit: limit)
        assert_equal full.first(limit).map(&:id), partial.map(&:id), "#{sort}: #{limit}"
      end
    end
  end

  test "opening status only evaluates candidates that can reach the requested page" do
    now = Time.current
    insert_shops(*Array.new(130) { |i| shop_attributes(name: "判定件数#{i}", created_at: now - i.minutes, last_confirmed_on: Date.current - i.days) })
    original = ShopOpeningStatus.instance_method(:for_row)
    calls = 0
    ShopOpeningStatus.define_method(:for_row) { |row| calls += 1; original.bind_call(self, row) }
    get root_url(sort: "recommended"), headers: request_headers
    assert_response :success
    assert_equal 30, calls
    assert_select ".result-hit-text", text: "130件ヒット"
    assert_equal 30, rendered_shop_names.size
    calls = 0
    get root_url(sort: "recommended", page: 2), headers: request_headers
    assert_equal 30, calls
    assert_equal "判定件数30", rendered_shop_names.first
  ensure
    ShopOpeningStatus.define_method(:for_row, original) if original
  end

  test "prepared narrow ranking keeps every sort page and live opening filter identical" do
    travel_to Time.zone.parse("2026-11-16 12:00") do
      now = Time.current
      insert_shops(*Array.new(610) do |i|
        shop_attributes(name: "候補読込#{i}", last_confirmed_on: Date.current - i.days, created_at: now - i.minutes,
          opening_hours_json: { "monday" => { "open" => i.even? ? "11:00" : "17:00", "close" => "23:00" } })
      end)
      scenarios = HomeController::SORT_OPTIONS.map { |sort| { sort: sort, page: 2 } } + [{ open_now: "1" }]
      expected = scenarios.map do |options|
        get root_path, params: options, headers: request_headers
        assert_response :success
        [rendered_shop_names, css_select(".result-hit-text").text]
      end
      with_precomputed_seo_snapshot do
        scenarios.each_with_index do |options, index|
          get root_path, params: options, headers: request_headers
          assert_response :success
          assert_equal expected[index], [rendered_shop_names, css_select(".result-hit-text").text]
        end
        queries = []
        callback = ->(*args) { queries << args.last[:sql] }
        ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get root_path, headers: request_headers }
        ranking = queries.find { |sql| sql.include?("non_smoking_priority") }
        assert ranking
        refute_includes ranking, "opening_hours_json"
        schedule = queries.find { |sql| sql.match?(/SELECT.*opening_hours_json.*FROM "shops"/m) && !sql.include?("confirmed_on_sort") }
        assert schedule
        # Ranking selects only a page prefix; schedules for discarded candidates
        # never need to be transferred or parsed.
        assert_match(/WHERE "shops"."id" IN/, schedule)
        display_reads = queries.select { |sql| sql.include?("shops.address") || sql.include?('"shops"."address"') }
        assert_equal 1, display_reads.size, "current schedules and final cards must share one small read"
        Shop.where(name: "候補読込0").update_all(opening_hours_json: { "monday" => { "closed" => true } })
        get root_path, params: { q: "候補読込0", open_now: "1" }, headers: request_headers
        assert_response :success
        assert_select ".result-hit-text", text: "0件ヒット"
      end
    end
  end

  test "indexed recommended public states retain current approval and latest report rules" do
    ids = insert_shops(
      shop_attributes(name: "公開対象", hold_reason: nil),
      shop_attributes(name: "過去禁煙", approved: false, on_hold: true, hold_reason: "was_non_smoking"),
      shop_attributes(name: "通報禁煙", approved: false, on_hold: true, hold_reason: "通報対応"),
      shop_attributes(name: "閉店保留", approved: false, on_hold: true, hold_reason: "closed"),
      shop_attributes(name: "未承認", approved: false, hold_reason: nil)
    )
    ShopReport.create!(shop_id: ids[2], reason: "禁煙になった", status: :resolved)
    get root_path, headers: request_headers
    before = [rendered_shop_names, css_select(".result-hit-text").text]
    with_precomputed_seo_snapshot do
      queries = []
      callback = ->(*args) { queries << args.last[:sql] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get root_path, headers: request_headers }
      assert_response :success
      assert_equal before, [rendered_shop_names, css_select(".result-hit-text").text]
      assert queries.any? { |sql| sql.include?("UNION ALL") && sql.include?("non_smoking_priority") }
      ShopReport.create!(shop_id: ids[2], reason: "閉店した", status: :resolved)
      get root_path, headers: request_headers
      assert_response :success
      refute_includes rendered_shop_names, "通報禁煙"
      assert_select ".result-hit-text", text: "2件ヒット"
    end
  end

  test "renders the empty state when no shops exist" do
    get root_url, headers: request_headers

    assert_response :success
    assert_select ".result-hit-text", text: "0件ヒット"
    assert_select ".shop-card", count: 0
    assert_select ".empty-state", text: /該当する店舗はありません/
  end

  test "area page shows only published recommended articles in the existing order" do
    insert_shops(shop_attributes(name: "梅田の店舗", area: "梅田", address: "大阪市北区梅田"))
    insert_articles(
      article_attributes(title: "公開2", slug: "published-2", recommended_order: 2),
      article_attributes(title: "公開1", slug: "published-1", recommended_order: 1),
      article_attributes(title: "非公開", slug: "draft", published: false, recommended_order: 0)
    )

    get umeda_url, headers: request_headers

    assert_response :success
    links = css_select("a[href^='/articles/']").map { |node| node.text.strip }
    assert_equal %w[公開1 公開2], links
    assert_no_match(/非公開/, response.body)
  end

  test "reflects shop and article additions and updates on the next request" do
    shop_id = insert_shops(
      shop_attributes(name: "更新前店舗", area: "梅田", address: "大阪市北区梅田")
    ).first
    article_id = insert_articles(
      article_attributes(title: "更新前記事", slug: "updated-article")
    ).first

    get umeda_url, headers: request_headers

    assert_response :success
    assert_includes rendered_shop_names, "更新前店舗"
    assert_select "a[href='/articles/updated-article']", text: "更新前記事"

    Shop.where(id: shop_id).update_all(name: "更新後店舗")
    Article.where(id: article_id).update_all(title: "更新後記事")
    insert_shops(shop_attributes(name: "追加店舗", area: "梅田", address: "大阪市北区梅田"))
    insert_articles(article_attributes(title: "追加記事", slug: "added-article", recommended_order: 1))

    get umeda_url, headers: request_headers

    assert_response :success
    assert_includes rendered_shop_names, "更新後店舗"
    assert_includes rendered_shop_names, "追加店舗"
    assert_select "a[href='/articles/updated-article']", text: "更新後記事"
    assert_select "a[href='/articles/added-article']", text: "追加記事"
    assert_no_match(/更新前店舗|更新前記事/, response.body)
  end

  test "loads full shop rows only for the visible page" do
    insert_shops(*Array.new(31) { |index| shop_attributes(name: format("店舗%02d", index)) })
    shop_sql = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |event|
      sql = event.payload[:sql].to_s.gsub(/\s+/, " ")
      shop_sql << sql if sql.include?('FROM "shops"') && sql.match?(/\ASELECT/i)
    end

    get root_url, headers: request_headers

    assert_response :success
    ranking_query = shop_sql.find { |sql| sql.include?("confirmed_on_sort") }
    full_row_query = shop_sql.find { |sql| sql.match?(/"?shops"?\."?name"?/) }
    assert ranking_query
    assert_not_includes ranking_query, "shops.*"
    assert full_row_query
    assert_not_includes full_row_query, "raw_import_text"
    assert_match(/WHERE "shops"."id" IN/, full_row_query)
    assert_equal 30, rendered_shop_names.size
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  test "tracks one public page view per visitor per day" do
    assert_difference("PageView.count", 1) do
      2.times do
        get root_url, headers: request_headers("HTTP_USER_AGENT" => USER_AGENT)
        assert_response :success
      end
    end
  end

  test "ranking instantiates shop models only for the visible page and skips editor preloads" do
    insert_shops(*Array.new(61) { |index| shop_attributes(name: "軽量店舗#{index}") })
    loaded = 0
    subscriber = ActiveSupport::Notifications.subscribe("instantiation.active_record") do |event|
      loaded += event.payload[:record_count] if event.payload[:class_name] == "Shop"
    end
    get root_url, headers: request_headers
    assert_response :success
    assert_equal 30, rendered_shop_names.size
    assert_equal 30, loaded
    assert_select "link[rel='modulepreload'][href*='trix']", count: 0
    assert_select "link[rel='modulepreload'][href*='actiontext']", count: 0
    assert_select "link[rel='modulepreload'][href*='article_table_controller']", count: 0
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  test "has a partial index for the daily public page view lookup" do
    index = ActiveRecord::Base.connection.indexes(:page_views).find do |candidate|
      candidate.name == "index_page_views_on_daily_identity_without_shop"
    end

    assert index
    assert_equal %w[path ip_hash created_at], index.columns
    assert_equal "shop_id IS NULL", index.where
  end

  test "keyword variants keep AND matching approval filters pagination and geographic scope" do
    insert_shops(shop_attributes(name: "Ｃａｆｅ・ＢＯＮＤ", address: "大阪市浪速区難波1-1", nearest_station: "なんば駅", genre: "カフェ"),
      shop_attributes(name: "無関係のカフェ", address: "大阪市北区梅田", genre: "カフェ"),
      shop_attributes(name: "Ｃａｆｅ ＢＯＮＤ 非公開", approved: false))
    get root_path, params: { q: "cafebond ナンバ" }, headers: request_headers
    assert_response :success
    assert_equal ["Ｃａｆｅ・ＢＯＮＤ"], rendered_shop_names
    get root_path, params: { q: "難波 かふぇ" }, headers: request_headers
    assert_equal ["Ｃａｆｅ・ＢＯＮＤ"], rendered_shop_names
    get root_path, params: { station: "ナンバ" }, headers: request_headers
    assert_equal ["Ｃａｆｅ・ＢＯＮＤ"], rendered_shop_names
    get root_path, params: { station: "-" }, headers: request_headers
    assert_empty rendered_shop_names
    get root_path, params: { q: "cafebond", genre: "居酒屋" }, headers: request_headers
    assert_empty rendered_shop_names
    get "/areas/osaka-kita", params: { q: "cafebond" }, headers: request_headers
    assert_empty rendered_shop_names
    get root_path, params: { q: "カフェ 存在しない語" }, headers: request_headers
    assert_empty rendered_shop_names
  end

  test "search accepts pasted shop title station and interchangeable separators" do
    insert_shops(shop_attributes(name: "立ち寿司ホルモン 新鮮や！", nearest_station: "近鉄日本橋駅"))
    ["立ち寿司ホルモン 新鮮や 近鉄日本橋", "立ち寿司ホルモン 新鮮や！｜近鉄日本橋", "立ち寿司ホルモン／新鮮や！、近鉄日本橋"].each do |q|
      get root_path, params: { q: q }, headers: request_headers
      assert_response :success
      assert_equal ["立ち寿司ホルモン 新鮮や！"], rendered_shop_names
    end
  end

  private

  def request_headers(extra = {})
    {
      "HTTP_HOST" => "www.example.com",
      "HTTP_USER_AGENT" => "Googlebot"
    }.merge(extra)
  end

  def rendered_shop_names
    css_select(".shop-card__titleLink").map { |node| node.text.strip }
  end

  def insert_shops(*rows)
    Shop.insert_all!(rows)
    rows.map { |row| Shop.find_by!(name: row.fetch(:name)).id }
  end

  def insert_reviews(*rows)
    Review.insert_all!(rows)
  end

  def insert_articles(*rows)
    Article.insert_all!(rows)
    rows.map { |row| Article.find_by!(slug: row.fetch(:slug)).id }
  end

  def shop_attributes(name:, **overrides)
    now = Time.zone.local(2026, 7, 30, 12, 0, 0)
    {
      name:,
      address: "大阪市北区梅田1-1",
      area: "梅田",
      genre: "居酒屋",
      nearest_station: "梅田駅",
      approved: true,
      rejected: false,
      on_hold: false,
      smoking_area: Shop.smoking_areas[:all_smoking],
      smoking_type: Shop.smoking_types[:both_ok],
      opening_hours_json: {},
      import_metadata: {},
      seat_type_tags: [],
      last_confirmed_on: Date.new(2026, 7, 30),
      created_at: now,
      updated_at: now
    }.merge(overrides)
  end

  def review_attributes(shop_id:, rating:)
    {
      shop_id:,
      rating:,
      approved: true,
      status: 0,
      author_name: "確認者",
      comment: "確認済み",
      created_at: Time.zone.local(2026, 7, 30, 12, 0, 0),
      updated_at: Time.zone.local(2026, 7, 30, 12, 0, 0)
    }
  end

  def article_attributes(title:, slug:, **overrides)
    now = Time.zone.local(2026, 7, 30, 12, 0, 0)
    {
      title:,
      slug:,
      summary: "#{title}の概要",
      published: true,
      published_at: now,
      recommended_areas: "umeda",
      recommended_order: 0,
      created_at: now,
      updated_at: now
    }.merge(overrides)
  end
end
