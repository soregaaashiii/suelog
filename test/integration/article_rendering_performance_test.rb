require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"

class ArticleRenderingPerformanceTest < ActionDispatch::IntegrationTest
  include SeoSnapshotTestHelpers
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    @shops = 18.times.map do |i|
      Shop.create!(name: "軽量化検証カフェ#{i}", address: "大阪市北区梅田1-1", genre: "カフェ", approved: true,
        last_confirmed_on: Date.current, smoking_area: :all_smoking, smoking_type: :both_ok)
    end
    @article = Article.create!(title: "店舗カード多数の記事", slug: "many-shop-cards", published: true,
      body: @shops.map { |s| "[shop id=#{s.id}]" }.join("\n"))
  end

  test "article preserves all shop cards while bounding attachment queries" do
    queries = []
    ActiveRecord::Base.uncached do
      ActiveSupport::Notifications.subscribed(->(*args) { event = ActiveSupport::Notifications::Event.new(*args); queries << event.payload[:sql] unless event.payload[:name] == "SCHEMA" }, "sql.active_record") do
        get article_path(@article), headers: { "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }
      end
    end
    assert_response :success
    assert_select ".refine-article-shop-card", count: 18
    assert_select ".refine-article-shop-card__photo img", count: 18
    image_queries = queries.count { |sql| sql.match?(/SELECT.*active_storage_(attachments|blobs)/i) }
    assert_operator image_queries, :<=, 16, "Photo lookups must stay bounded as cards increase"
    puts "ARTICLE_PROFILE queries=#{queries.size} attachment_queries=#{image_queries} bytes=#{response.body.bytesize}"
    @shops.first.update!(name: "更新後の店舗名")
    get article_path(@article)
    assert_select ".refine-article-shop-card h3", text: "更新後の店舗名"
  end

  test "index loads display fields only and keeps every published article" do
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << ActiveSupport::Notifications::Event.new(*args).payload[:sql] }, "sql.active_record") do
      get articles_path
    end
    assert_response :success
    rows = queries.select { |sql| sql.match?(/SELECT.*FROM "articles"/i) }
    assert rows.any?
    assert rows.none? { |sql| sql.include?('"articles".*') || sql.include?('"admin_note"') || sql.include?('"content"') }
    assert_select ".article-list-item__title a", count: Article.published.count
    index = Article.connection.indexes(:articles).find { |entry| entry.name == "idx_articles_public_listing" }
    assert_equal %w[published published_at created_at], index.columns
  end

  test "list fragment cache is batched and article edits appear immediately" do
    old_enabled, old_store = ArticlesController.perform_caching, ActionView::PartialRenderer.collection_cache
    ArticlesController.perform_caching = true
    ActionView::PartialRenderer.collection_cache = ActiveSupport::Cache::MemoryStore.new
    get articles_path
    events = []
    ActiveSupport::Notifications.subscribed(->(*args) { events << ActiveSupport::Notifications::Event.new(*args).payload }, "render_collection.action_view") do
      get articles_path
    end
    assert_response :success
    assert events.any? { |event| event[:cache_hits].to_i.positive? }
    @article.update!(title: "キャッシュ更新後のタイトル", summary: "更新後の紹介文")
    get articles_path
    assert_select ".article-list-item__title a", text: "キャッシュ更新後のタイトル"
    assert_select ".article-list-item__summary", text: "更新後の紹介文"
  ensure
    ArticlesController.perform_caching, ActionView::PartialRenderer.collection_cache = old_enabled, old_store
  end

  test "footer ranks reuse IDs but recheck approval and load current shop details" do
    previous_store = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    get article_path(@article)
    ids = Rails.cache.read(["article-popular-ids/v1", 3, Time.current.to_i / 60])
    assert ids.present?
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << ActiveSupport::Notifications::Event.new(*args).payload[:sql] }, "sql.active_record") do
      get article_path(@article)
    end
    assert queries.none? { |sql| sql.include?("GROUP BY") && sql.include?("shop_clicks") }
    revoked = Shop.find(ids.first)
    revoked.update_columns(approved: false)
    get article_path(@article)
    assert_response :success
    assert_select ".refine-article-shop-list__card h3", text: revoked.name, count: 0
    assert_select ".refine-article-shop-list__card", count: 3
  ensure
    Rails.cache = previous_store
  end

  test "sparse click ranking retains count order and fills remaining places with zero click shops" do
    [8, 5, 2, 1].each_with_index do |count, index|
      count.times { @shops[index].shop_clicks.create!(kind: "article_shop_click", article: @article) }
    end
    get article_path(@article)
    assert_response :success
    names = css_select(".refine-article-shop-list__card h3").map(&:text)
    assert_equal @shops.first(3).map(&:name), names
    ShopClick.where(shop_id: @shops.drop(1).map(&:id)).delete_all
    get article_path(@article)
    names = css_select(".refine-article-shop-list__card h3").map(&:text)
    assert_equal 3, names.size
    assert_equal @shops.first.name, names.first
  end

  test "prepared popular recommendations keep ranking and current approval without history aggregation" do
    [8, 5, 2, 1].each_with_index do |count, index|
      count.times { @shops[index].shop_clicks.create!(kind: "article_shop_click", article: @article) }
    end
    with_precomputed_seo_snapshot do
      queries = []
      callback = ->(*args) { queries << args.last[:sql] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get article_path(@article) }
      assert_response :success
      assert_equal @shops.first(3).map(&:name), css_select(".refine-article-shop-list__card h3").map(&:text)
      refute queries.any? { |sql| sql.include?("shop_clicks") && sql.include?("GROUP BY") }
      @shops.first.update_columns(approved: false)
      get article_path(@article)
      assert_equal @shops[1..3].map(&:name), css_select(".refine-article-shop-list__card h3").map(&:text)
    end
  end

  test "article search still matches body and excludes drafts and future publications" do
    @article.update!(body: "本文だけの検索ワード")
    Article.create!(title: "下書き", slug: "draft-search", published: false, body: "本文だけの検索ワード")
    Article.create!(title: "予約公開", slug: "future-search", published: true, published_at: 1.day.from_now, body: "本文だけの検索ワード")
    get articles_path, params: { q: "本文だけの検索ワード" }
    assert_response :success
    assert_select ".article-list-item__title a", text: @article.title, count: 1
    assert_select ".article-list-item__title a", text: "下書き", count: 0
    assert_select ".article-list-item__title a", text: "予約公開", count: 0
  end
end
