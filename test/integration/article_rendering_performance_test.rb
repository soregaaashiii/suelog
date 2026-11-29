require "test_helper"

class ArticleRenderingPerformanceTest < ActionDispatch::IntegrationTest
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
