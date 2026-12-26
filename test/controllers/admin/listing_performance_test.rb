require "test_helper"

class Admin::ListingPerformanceTest < ActionDispatch::IntegrationTest
  setup do
    creds = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(creds[1], creds[2]), "User-Agent" => "Mozilla/5.0 test" }
    now = Time.current
    Shop.insert_all!(60.times.map { |i| { name: "AdminSpeed#{i.to_s.rjust(3, '0')}", genre: "カフェ", address: "AdminSpeed住所#{i}", source: i.even? ? "source_a" : "source_b", approved: i.even?, rejected: i % 7 == 0, on_hold: i % 11 == 0, smoking_unverified: i % 4 == 0, raw_import_text: "x" * 20_000, created_at: now - i.hours, updated_at: now } })
    @shops = Shop.where("name LIKE 'AdminSpeed%'").order(:id).to_a
    @article = Article.create!(title: "AdminSpeed記事", slug: "admin-speed", published: true)
    @shops.each_with_index do |shop, index|
      (index % 5).times { |n| shop.shop_clicks.create!(kind: ShopClick::KINDS[n % 4], article: n % 4 == 3 ? @article : nil) }
    end
  end

  def assigns = request.get_header("action_controller.instance").view_assigns

  test "click pagination retains every sort and reads no individual click models" do
    scope = Shop.where(id: @shops.map(&:id))
    totals = @shops.to_h { |s| [s.id, s.shop_clicks.count] }
    %w[clicks_desc clicks_asc name_asc newest oldest].each do |sort|
      expected = case sort
      when "clicks_desc" then @shops.sort_by { |s| [-totals[s.id], -s.id] }.map(&:id)
      when "clicks_asc" then @shops.sort_by { |s| [totals[s.id], -s.id] }.map(&:id)
      when "name_asc" then scope.order(name: :asc, id: :desc).pluck(:id)
      when "newest" then scope.order(created_at: :desc, id: :desc).pluck(:id)
      else scope.order(created_at: :asc, id: :asc).pluck(:id)
      end
      loaded = 0
      subscriber = ActiveSupport::Notifications.subscribe("instantiation.active_record") { |event| loaded += event.payload[:record_count] if event.payload[:class_name] == "ShopClick" }
      get admin_shop_clicks_path, params: { status: "all", q: "AdminSpeed", sort: sort, per: 10, page: 2 }, headers: @headers
      assert_response :success
      assert_equal expected.slice(10, 10), assigns["shops"].map(&:id), sort
      assert_equal 60, assigns["total_count"]
      assert_equal 6, assigns["total_pages"]
      assert_equal 0, loaded
      assert assigns["shops"].all? { |shop| !shop.has_attribute?(:raw_import_text) }
      assigns["shop_click_counts"].each { |id, counts| assert_equal totals[id], counts[:total] }
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
    end
  end

  test "click list publication tags follow public listing including non smoking stores" do
    @shops[0].update_columns(approved: true, on_hold: false)
    @shops[1].update_columns(approved: false, on_hold: false)
    @shops[2].update_columns(approved: true, on_hold: true, hold_reason: "その他")
    @shops[3].update_columns(approved: false, on_hold: true, hold_reason: "became_non_smoking")
    get admin_shop_clicks_path, params: { status: "all", q: "AdminSpeed", per: 100 }, headers: @headers
    assert_response :success
    public_ids = Shop.public_listing.where(id: @shops.map(&:id)).pluck(:id)
    @shops.each do |shop|
      assert_select "tbody tr", text: /#{Regexp.escape(shop.name)}/ do
        expected = public_ids.include?(shop.id) ? "published" : "unpublished"
        assert_select "[data-publication-status='#{expected}']", text: expected == "published" ? "公開" : "未公開"
      end
    end
  end

  test "click search matches an exact shop id and preserves text search and filters" do
    shop = @shops.first
    get admin_shop_clicks_path, params: { status: "all", q: " #{shop.id} " }, headers: @headers
    assert_response :success
    assert_equal [shop.id], assigns["shops"].map(&:id)
    assert_select "input[name=q][placeholder='店舗ID・店名・住所・駅で検索']"

    get admin_shop_clicks_path, params: { status: "all", source: "source_b", q: shop.id.to_s }, headers: @headers
    assert_empty assigns["shops"]

    get admin_shop_clicks_path, params: { status: "all", q: shop.name }, headers: @headers
    assert_equal [shop.id], assigns["shops"].map(&:id)

    get admin_shop_clicks_path, params: { status: "all", q: "#{shop.id}invalid" }, headers: @headers
    assert_empty assigns["shops"]
  end

  test "click filters and current counts stay fresh" do
    { "approved" => ->(s) { s.approved? }, "pending" => ->(s) { !s.approved? && !s.rejected? && !s.on_hold? }, "hold" => ->(s) { s.on_hold? }, "unverified" => ->(s) { s.smoking_unverified? }, "rejected" => ->(s) { s.rejected? } }.each do |status, predicate|
      expected = @shops.select { |s| s.source == "source_a" && predicate.call(s) }.map(&:id)
      get admin_shop_clicks_path, params: { status: status, source: "source_a", q: "AdminSpeed", per: 100 }, headers: @headers
      assert_response :success
      assert_equal expected.sort, assigns["shops"].map(&:id).sort
    end
    @shops.first.shop_clicks.create!(kind: "phone_click")
    get admin_shop_clicks_path, params: { status: "all", q: @shops.first.name }, headers: @headers
    assert_equal 1, assigns["shop_click_counts"][@shops.first.id][:total]
  end

  test "affiliate setup count avoids access aggregation and list excludes import documents" do
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << ActiveSupport::Notifications::Event.new(*args).payload[:sql] }, "sql.active_record") do
      get admin_shops_path, params: { status: "hotpepper_missing", q: "AdminSpeed", per: 10 }, headers: @headers
    end
    assert_response :success
    counts = queries.select { |sql| sql.match?(/SELECT COUNT\(\*\) FROM "shops"/) }
    assert counts.any?
    assert counts.none? { |sql| sql.include?("affiliate_access") }
    assert assigns["shops"].all? { |shop| !shop.has_attribute?(:raw_import_text) && shop.has_attribute?(:affiliate_access_count) }
  end

  test "article summaries count only the page and retain unknown articles" do
    shop = @shops.first
    6.times { shop.shop_clicks.create!(kind: "article_shop_click", article: @article) }
    3.times { shop.shop_clicks.create!(kind: "article_shop_click") }
    stats = Admin::ShopClickPage.new([shop.id]).call
    assert_equal 9, stats[:counts][shop.id][:article_shop_click]
    assert_equal 100.0, stats[:counts][shop.id][:article_flow_rate]
    assert_equal [6, 3], stats[:articles][shop.id].map { |row| row[:count] }
    assert_equal @article.id, stats[:articles][shop.id].first[:article].id
    assert_nil stats[:articles][shop.id].last[:article]
  end

  test "duplicate badges preserve matches priority and visible row exclusions in one query" do
    visible = @shops.first(5)
    attrs = [
      { name: visible[0].name, approved: false, rejected: false },
      { address: visible[1].address, approved: true, rejected: false },
      { normalized_phone: "0666666666", approved: false, rejected: true },
      { place_id: "admin-speed-place", approved: false, rejected: false }
    ]
    visible[2].update_columns(normalized_phone: "0666666666")
    visible[3].place_id = "admin-speed-place"
    attrs.each_with_index { |a, i| Shop.insert_all!([{ name: "Duplicate#{i}", created_at: Time.current, updated_at: Time.current }.merge(a)]) }
    controller = Admin::ShopsController.new
    queries = []
    result = nil
    ActiveSupport::Notifications.subscribed(->(*args) { queries << ActiveSupport::Notifications::Event.new(*args).payload[:sql] }, "sql.active_record") do
      result = controller.send(:build_duplicate_states_for, visible)
    end
    assert_equal [:pending_only, :approved_or_rejected, :approved_or_rejected, :pending_only, :none], visible.map { |shop| result[shop.id] }
    assert_equal 1, queries.count { |sql| sql.match?(/SELECT .*FROM "shops"/) }
  end

  test "view summary keeps shopless views in total and excludes them from ranking" do
    PageView.delete_all
    assert_equal({ total: 0, shops: [] }, Admin::PageViewSummary.new.call)
    2.times { PageView.create!(path: "/") }
    PageView.create!(path: "/shops/#{@shops.first.id}", shop: @shops.first)
    queries = []
    result = nil
    ActiveSupport::Notifications.subscribed(->(*args) { queries << ActiveSupport::Notifications::Event.new(*args).payload[:sql] }, "sql.active_record") do
      result = Admin::PageViewSummary.new.call
    end
    assert_equal 3, result[:total]
    assert_equal [[@shops.first.id, 1]], result[:shops].map { |shop| [shop.id, shop.views.to_i] }
    assert_equal 1, queries.count { |sql| sql.include?("FROM page_views") }
  end

  test "analytics preserves global views article clicks destinations and rates" do
    @shops.first.shop_clicks.create!(kind: "article_shop_click", article: @article)
    4.times { @shops.first.shop_clicks.create!(kind: "affiliate_click") }
    3.times { PageView.create!(shop: @shops.first, path: "/shops/#{@shops.first.id}") }
    expected_views = PageView.joins(:shop).group("shops.id").count
    expected_clicks = ShopClick.where(kind: "article_shop_click", article: @article).count
    get admin_analytics_path, headers: @headers
    assert_response :success
    assert_equal PageView.count, assigns["total_views"]
    assert_equal expected_views, assigns["by_shop"].to_h { |shop| [shop.id, shop.views.to_i] }
    article_row = assigns["article_shop_click_rankings"].find { |row| row.article_id == @article.id }
    assert_equal expected_clicks, article_row.clicks_count.to_i
    expected_destinations = ShopClick.where(kind: "article_shop_click", article: @article).joins(:shop).group(:shop_id).count
    assert_equal expected_destinations, assigns["article_shop_click_destinations"][@article.id].to_h { |row| [row.shop_id, row.clicks_count.to_i] }
    assert_includes response.body, @article.title
    get admin_analytics_path, params: { article_click_sort: "last_7_days" }, headers: @headers
    assert_response :success
    assert_equal expected_clicks, assigns["article_shop_click_rankings"].find { |row| row.article_id == @article.id }.clicks_count.to_i
  end
end
