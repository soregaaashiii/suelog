require "test_helper"

class Admin::ArticlePreviewTest < ActionDispatch::IntegrationTest
  setup do
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
    @shop = Shop.create!(name: "プレビュー店舗", address: "大阪府大阪市北区梅田1-2-3", genre: "カフェ", approved: true, last_confirmed_on: Date.current)
    @article = Article.create!(title: "公開予約プレビュー", slug: "scheduled-preview", published: true, published_at: 3.days.from_now,
      body: "<p>[sidebar_links]</p><p>予約中の本文</p><table><tr><th>区分</th><th>内容</th></tr><tr><td>確認</td><td>同じ表</td></tr></table><p>[shop id=#{@shop.id}]</p>")
  end

  test "scheduled preview is authenticated uses public layout and leaves publication unchanged" do
    get article_path(@article)
    assert_response :not_found
    get preview_admin_article_path(@article)
    assert_response :unauthorized
    before = @article.attributes.slice("published", "published_at", "updated_at")
    assert_no_difference -> { ShopClick.count } do
      get preview_admin_article_path(@article), headers: @headers
    end
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_select "meta[name='robots'][content='noindex,follow']"
    assert_select ".article-layout .article-main", count: 1
    assert_select ".article-sidebar .sidebar-links", count: 1
    assert_select ".article-main", text: /予約中の本文/
    assert_select ".article-main table", text: /同じ表/
    assert_select ".article-main a[href='#{shop_path(@shop)}']"
    assert_equal before, @article.reload.attributes.slice("published", "published_at", "updated_at")
    assert_not @article.publishable?
    get articles_path
    assert_select "a[href='#{article_path(@article)}']", count: 0
  end

  test "preview and public render the same article markup after scheduled publication" do
    get preview_admin_article_path(@article), headers: @headers
    preview = Nokogiri::HTML(response.body)
    preview_content = preview.at_css(".article-main").text.gsub(/\s+/, " ").strip
    travel_to @article.published_at + 1.minute do
      get article_path(@article)
      assert_response :success
      public_doc = Nokogiri::HTML(response.body)
      assert_equal preview_content, public_doc.at_css(".article-main").text.gsub(/\s+/, " ").strip
      assert_equal preview.at_css(".article-layout")["class"], public_doc.at_css(".article-layout")["class"]
      assert_select ".article-main a[href*='track_shop_click']"
    end
  end

  test "drafts also have preview links in list and editor" do
    @article.update!(published: false)
    get admin_articles_path, headers: @headers
    assert_select "a[href='#{preview_admin_article_path(@article)}']", text: "プレビュー"
    get edit_admin_article_path(@article), headers: @headers
    assert_select "a[href='#{preview_admin_article_path(@article)}']", text: "プレビュー"
    get preview_admin_article_path(@article), headers: @headers
    assert_response :success
    get article_path(@article)
    assert_response :not_found
  end
end
