require "test_helper"

class SeoUrlConsistencyTest < ActionDispatch::IntegrationTest
  UA = { "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }.freeze
  setup do
    Shop.update_all(approved: false, on_hold: false)
    Rails.cache.clear
    now = Time.current
    Shop.insert_all!(Array.new(42) do |i|
      { name: "SEO整合#{i}", address: "大阪府大阪市北区梅田1-1", area: "梅田", nearest_station: "大阪駅から100m",
        genre: i < 32 ? "居酒屋" : "カフェ", approved: true, on_hold: false, smoking_unverified: false,
        smoking_area: 1, smoking_type: 0, created_at: now, updated_at: now }
    end)
  end

  test "legacy and discovery pages expose one condition specific H1" do
    get "/umeda/genre/izakaya", headers: UA
    assert_response :success
    assert_select "h1", count: 1, text: "梅田で喫煙できる居酒屋"
    assert_select "meta[name=robots][content='index,follow']"
    get "/umeda/smoking/paper", headers: UA
    assert_response :success
    assert_select "h1", count: 1, text: "梅田の紙タバコが吸える店"
  end

  test "invalid conditions and out of range pagination are not successful duplicate pages" do
    %w[/umeda/smoking/invalid /?area=tokyo /umeda/genre/izakaya?page=999999 /?page=0 /?page=abc].each do |path|
      get path, headers: UA
      assert_response :not_found, path
    end
    get "/umeda/smoking/smoking_allowed?utm_source=test", headers: UA
    assert_redirected_to "/umeda/smoking/all_smoking?utm_source=test"
    assert_equal 301, response.status
    get "/umeda/genre", headers: UA
    assert_redirected_to "/umeda"
  end

  test "pagination canonical identifies the requested page and query searches remain noindex" do
    get "/umeda/genre/izakaya?page=2", headers: UA
    assert_response :success
    assert_select "link[rel=canonical][href='http://www.example.com/umeda/genre/izakaya?page=2']"
    assert_select "meta[name=robots][content='noindex,follow']"
    get "/umeda/genre/izakaya?utm_source=test", headers: UA
    assert_select "link[rel=canonical][href='http://www.example.com/umeda/genre/izakaya']"
    assert_select "meta[name=robots][content='index,follow']"
    get "/umeda/genre/izakaya?genre=cafe", headers: UA
    assert_select "meta[name=robots][content='noindex,follow']"
    get "/?unsupported=1", headers: UA
    assert_select "meta[name=robots][content='noindex,follow']"
  end

  test "articles use a query independent canonical and unpublished shops remain noindex" do
    article = Article.create!(title: "canonical記事", slug: "seo-canonical", published: true)
    get "/articles/#{article.slug}?utm_source=test", headers: UA
    assert_response :success
    assert_select "link[rel=canonical][href='http://www.example.com/articles/seo-canonical']"
    assert_select "meta[property='og:image']"
    shop = Shop.first
    shop.update_columns(approved: false)
    get "/shops/#{shop.id}", headers: UA
    assert_response :success
    assert_select "meta[name=robots][content='noindex,follow']"
  end

  test "legacy publication excludes empty and thin pages from sitemap" do
    legacy = LegacySeoPages.new
    assert legacy.decision(legacy.definition('/umeda/genre/izakaya'))[:published]
    assert_equal 32, legacy.decision(legacy.definition('/umeda/genre/izakaya'))[:count]
    assert_not legacy.decision(legacy.definition('/namba'))[:published]
    get "/sitemaps/pages.xml", headers: UA
    assert_includes response.body, "https://suelog.jp/umeda/genre/izakaya"
    assert_not_includes response.body, "https://suelog.jp/namba"
    get "/namba", headers: UA
    assert_response :not_found
  end
end
