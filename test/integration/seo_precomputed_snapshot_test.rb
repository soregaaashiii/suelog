require "test_helper"
require "tmpdir"

class SeoPrecomputedSnapshotTest < ActionDispatch::IntegrationTest
  setup do
    Shop.update_all(approved: false, on_hold: false)
    Article.update_all(published: false)
    Rails.cache.clear
    @directory = Pathname(Dir.mktmpdir("seo-snapshot-test"))
    Thread.current[:seo_snapshot_directory] = @directory
    SeoSnapshot.clear_memory!
    now = Time.current
    Shop.insert_all!(Array.new(30) do |i|
      { name: "事前集計店舗#{i}", address: "大阪府吹田市江坂町1-1", nearest_station: "江坂駅から100m",
        genre: i < 20 ? "居酒屋" : "カフェ", approved: true, on_hold: false, rejected: false,
        smoking_unverified: false, smoking_area: 1, smoking_type: i < 12 || i >= 20 ? 0 : 1,
        created_at: now, updated_at: now }
    end)
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name:\s*"([^"]+)",\s*password:\s*"([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
  end

  teardown do
    Thread.current[:seo_snapshot_strict] = nil
    Thread.current[:seo_snapshot_directory] = nil
    SeoSnapshot.clear_memory!
    FileUtils.remove_entry(@directory) if @directory&.exist?
  end

  test "cooperative scheduling preserves every generated section under foreground pressure" do
    travel_to Time.zone.local(2026, 12, 31, 12, 0) do
      expected = SeoSnapshot.build
      elapsed = 0.0
      actual = SeoRefreshBudget.run(pressure: -> { { "running" => 5, "max_threads" => 5, "pool_capacity" => 0, "backlog" => 3 } },
        sleeper: ->(s) { elapsed += s }, clock: -> { elapsed }) { SeoSnapshot.build }
      assert_equal expected, actual
      assert_equal SeoSnapshot::REQUIRED_SECTIONS.sort, actual.fetch("sections").keys.sort
      assert_operator elapsed, :>, 0
    end
  end

  test "unchanged structural inputs reuse derived sections but current access scores still refresh" do
    travel_to Time.current.change(sec: 0) do
      first = SeoSnapshot.build
      SeoSnapshot.publish(first)
      shop = Shop.approved.first
      PageView.create!(shop: shop, path: "/shops/#{shop.id}", is_bot: false)
      next_generation = SeoSnapshot.build(previous_generation: first)
      assert_equal SeoSnapshotSource::REUSABLE, next_generation.fetch("reused_sections")
      SeoSnapshotSource::REUSABLE.each { |key| assert_same first.fetch("sections").fetch(key), next_generation.fetch("sections").fetch(key) }
      assert_equal 1, next_generation.fetch("sections").fetch(:listing_signals).fetch("access").fetch(shop.id)
      assert_equal SeoSnapshot.build.fetch("sections"), next_generation.fetch("sections")
      Shop.where(id: shop.id).update_all(name: "updated without changing timestamps")
      changed = SeoSnapshot.build(previous_generation: first)
      assert_empty changed.fetch("reused_sections")
      assert_equal SeoSnapshot.build.fetch("sections"), changed.fetch("sections")
    end
  end

  test "one bounded source pass feeds all aggregates and cold readers issue no SQL" do
    queries = []
    record = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] if payload[:sql].match?(/SELECT.*FROM ["`]?shops/i) }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record") { assert SeoSnapshot.refresh!(required: true) }
    assert_equal 2, queries.size, "one ID cursor and one shared scalar projection for this batch"
    Thread.current[:seo_snapshot_strict] = true
    SeoSnapshot.clear_memory!
    Rails.cache.clear
    queries.clear
    ActiveSupport::Notifications.subscribed(record, "sql.active_record") do
      SeoSnapshot.pinned do
        directory = GeographicDirectory.new
        entry = directory.definition("region", "suita")
        assert_equal 30, directory.stats(entry).fetch("count")
        assert_equal 12, GeographicFacets.new(directory).stats(entry, GeographicFacets.new(directory).compound_definition("izakaya", "paper")).fetch("count")
        assert SeoPageCatalog.new.search(query: "吹田 居酒屋").any?
        assert LegacySeoPages.new.snapshot.is_a?(Hash)
        assert ShopDiscoveryPages.new.snapshot.is_a?(Hash)
        assert_includes PublicSitemap.new.index, "/sitemaps/pages.xml"
        assert_includes PublicSitemap.new.facets, "/areas/suita/genre/izakaya/smoking/paper"
        ArticlePageLinks.new.send(:references)
      end
    end
    assert_empty queries, "snapshot reads must not scan shops after cache eviction"
  end

  test "public and admin pages keep conditions while runtime cache loss does not rebuild" do
    SeoSnapshot.refresh!(required: true)
    Thread.current[:seo_snapshot_strict] = true
    Rails.cache.clear
    SeoSnapshot.clear_memory!
    get "/areas/suita/genre/izakaya/smoking/paper"
    assert_response :success
    assert_select "h1", text: /吹田市.*紙タバコ対応.*居酒屋/
    assert_select ".result-hit-text", text: "12件ヒット"
    assert_select ".geo-comparison tbody tr", count: 10
    assert_select "link[rel='canonical'][href='https://suelog.jp/areas/suita/genre/izakaya/smoking/paper']"
    assert_select "meta[name='robots'][content='index,follow']"
    get "/panel_8m4k/seo_pages", params: { q: "/areas/suita/genre/izakaya/smoking/paper" }, headers: @headers
    assert_response :success
    assert_select "tr[data-seo-path='/areas/suita/genre/izakaya/smoking/paper']"
    %w[/sitemap.xml /sitemaps/pages.xml /sitemaps/geographic-facets.xml].each do |path|
      get path
      assert_response :success
      assert response.headers["X-SEO-Snapshot-At"].present?
    end
    shop = Shop.approved.find_by!(genre: "居酒屋", smoking_type: 0)
    Shop.where(id: shop.id).update_all(approved: false)
    get "/areas/suita/genre/izakaya/smoking/paper"
    assert_response :success
    assert_select ".result-hit-text", text: "11件ヒット"
    assert_select ".shop-card__titleLink[href='/shops/#{shop.id}']", count: 0
  end

  test "public recommendation reads prepared scores without access or review aggregation" do
    shop = Shop.approved.find_by!(genre: "居酒屋", smoking_type: 0)
    PageView.create!(shop: shop, path: "/shops/#{shop.id}", is_bot: false)
    PageView.create!(shop: shop, path: "/shops/#{shop.id}", is_bot: true)
    ShopClick.create!(shop: shop, kind: "map_click")
    SeoSnapshot.refresh!(required: true)
    Thread.current[:seo_snapshot_strict] = true
    SeoSnapshot.clear_memory!
    queries = []
    record = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record") do
      SeoSnapshot.pinned do
        assert_equal 1, ShopRecommendationScore.new(Shop.public_listing.select(:id)).for(shop)
        assert_equal 30, PublicListingSignals.snapshot.fetch("total")
        assert_equal 1, PublicListingSignals.snapshot.fetch("clicks").fetch(shop.id)
      end
      get "/areas/suita/genre/izakaya/smoking/paper"
      assert_response :success
      get "/shops/#{shop.id}"
      assert_response :success
    end
    refute queries.any? { |sql| sql.include?("shop_clicks") && sql.include?("GROUP BY") }
    refute queries.any? { |sql| sql.match?(/SELECT.*(?:COUNT|AVG|SUM).*FROM ["`]?page_views/i) }
    refute queries.any? { |sql| sql.match?(/LEFT.*JOIN ["`]?reviews/i) }
    refute queries.any? { |sql| sql.match?(/SELECT COUNT\(\*\) FROM ["`]?shops/i) }
    rank_sql = queries.find { |sql| sql.include?("non_smoking_priority") }
    assert rank_sql
    refute_includes rank_sql, "hold_reason"
    refute_includes rank_sql, "shop_reports"
  end

  test "deployment refresh waits for an overlapping database refresh while scheduled refresh skips" do
    attempts = 0
    connection = Object.new
    connection.define_singleton_method(:select_all) { |_sql| [] } # No stale owner in this overlap scenario.
    connection.define_singleton_method(:select_value) do |_sql|
      attempts += 1
      attempts > 1
    end
    refute SeoSnapshot.send(:acquire_database_lock, connection, wait: false)
    assert_equal 1, attempts
    attempts = 0
    assert SeoSnapshot.send(:acquire_database_lock, connection, wait: true)
    assert_equal 2, attempts
  end

  test "missing artifact returns retryable 503 without generating an empty or full inventory" do
    Thread.current[:seo_snapshot_strict] = true
    queries = []
    record = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] if payload[:sql].match?(/SELECT.*FROM ["`]?shops/i) }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record") { get "/areas/suita" }
    assert_response :service_unavailable
    assert_equal "30", response.headers["Retry-After"]
    assert_empty queries
    assert_not SeoSnapshot.path.exist?
  end

  test "failed refresh retains the previous generation and expiry does not rebuild in requests" do
    SeoSnapshot.refresh!(required: true)
    bytes = SeoSnapshot.path.binread
    callback = ->(_name, _start, _finish, _id, payload) { raise "simulated source failure" if payload[:sql].match?(/SELECT.*FROM ["`]?shops/i) }
    assert_raises(RuntimeError) do
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { SeoSnapshot.refresh!(required: true) }
    end
    assert_equal bytes, SeoSnapshot.path.binread
    Thread.current[:seo_snapshot_strict] = true
    travel 20.minutes do
      SeoSnapshot.pinned { assert_equal 30, SeoSnapshot.read.fetch("source_shop_count") }
      assert SeoSnapshot.due?
      get "/areas/suita/genre/izakaya/smoking/paper"
      assert_response :success
    end
  end

  test "source scanning stays bounded as shop counts grow" do
    now = Time.current
    Shop.insert_all!(Array.new(501) { |i| { name: "追加店舗#{i}", approved: true, on_hold: false, address: "大阪府吹田市江坂町1-1", created_at: now, updated_at: now } })
    queries = []
    record = ->(_name, _start, _finish, _id, payload) { queries << payload if payload[:sql].match?(/SELECT.*FROM ["`]?shops/i) }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record") do
      source = SeoSnapshotSource.new
      assert_equal 531, source.public_rows.size
      assert_equal 531, source.approved_rows.size
      source.public_rows
    end
    assert_equal 4, queries.size, "two bounded batches share the same source rows"
    assert queries.all? { |payload| Array(payload[:binds]).size <= 510 }
  end

  test "an incomplete generation cannot replace a valid artifact" do
    SeoSnapshot.refresh!(required: true)
    bytes = SeoSnapshot.path.binread
    assert_raises(SeoSnapshot::Unavailable) { SeoSnapshot.publish({ "version" => 1, "sections" => {} }) }
    assert_equal bytes, SeoSnapshot.path.binread
  end

  test "a request pins one complete generation across atomic publication" do
    SeoSnapshot.refresh!(required: true)
    Thread.current[:seo_snapshot_strict] = true
    first = nil
    SeoSnapshot.pinned do
      first = SeoSnapshot.read
      newer = Marshal.load(Marshal.dump(first))
      newer["built_at"] += 1.minute
      SeoSnapshot.publish(newer)
      assert_same first, SeoSnapshot.read
    end
    SeoSnapshot.pinned do
      assert_equal first.fetch("built_at") + 1.minute, SeoSnapshot.read.fetch("built_at")
      assert SeoSnapshot.read.frozen?
    end
  end
end
