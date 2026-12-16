require "test_helper"
require_relative "../support/product_ad_http_stub"
class EcProductAdsTest < ActionDispatch::IntegrationTest
  include ProductAdHttpStub
  setup do
    @keys = %w[PRODUCT_ADS_ENABLED VALUECOMMERCE_SID VALUECOMMERCE_PID]
    @saved = ENV.to_h.slice(*@keys)
    ENV.update("PRODUCT_ADS_ENABLED" => "true", "VALUECOMMERCE_SID" => "123", "VALUECOMMERCE_PID" => "456")
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(config[1], config[2]), "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
  end
  teardown { @keys.each { |key| @saved.key?(key) ? ENV[key] = @saved[key] : ENV.delete(key) } }
  def product(ad, code)
    product = AdProduct.create!(provider: "yahoo", external_id: code, merchant_id: "456", name: "灰皿#{code}", price: 1200, available: true, expires_at: 1.hour.from_now, image_url: "https://item-shopping.c.yimg.jp/image.jpg", affiliate_url: "https://ck.jp.ap.valuecommerce.com/servlet/referral?sid=123&pid=456&vc_url=https%3A%2F%2Fstore.shopping.yahoo.co.jp%2Fshop%2F#{code}.html")
    ad.ad_candidates.create!(ad_product: product)
    product
  end
  test "existing admin form saves Yahoo settings and shows metrics with populated candidates" do
    post admin_affiliate_ads_path, headers: @headers, params: { affiliate_ad: { key: "yahoo-form", ad_type: "yahoo_auto", ec_settings: { providers: ["yahoo"], display_count: "2", refresh_hours: "6", excluded_keywords: "危険\n対象外", price_min: "100", price_max: "5000" } } }
    assert_redirected_to admin_affiliate_ads_path
    ad = AffiliateAd.find_by!(key: "yahoo-form")
    assert_equal 2, ad.settings["display_count"]
    assert_equal ["危険", "対象外"], ad.settings["excluded_keywords"]
    product(ad, "one")
    get edit_admin_affiliate_ad_path(ad), headers: @headers
    assert_response :success
    assert_select "h2", text: /Yahoo!ショッピング/
    assert_select "select[name='product[provider]'] option[value='yahoo']"
    assert_includes response.body, "ECサイト別実績"
    assert_includes response.body, "紐付けがない購入を0件と断定せず"
    patch admin_affiliate_ad_path(ad), headers: @headers, params: { affiliate_ad: { settings_json: "bad", ec_settings: { display_count: "2" } } }
    assert_response :unprocessable_entity
  end
  test "nearby map footer uses cross EC default with a separate page context and no external API" do
    ad = AffiliateAd.find_by(key: ProductAds::ArticleDefault::KEY) || ProductAds::ArticleDefault.install!
    ad.update!(active: true, placements: ["footer", "sidebar"], page_types: ["article", "map"])
    product(ad, "map-footer")
    with_product_http(->(*) { flunk "Map ad must not call external APIs or affiliate URLs" }) do
      get map_path
      assert_response :success
      nodes = Nokogiri::HTML(response.body).css("[data-product-ad-context-value]")
      assert_equal 1, nodes.size
      context = ProductAds::Context.decode(nodes.first["data-product-ad-context-value"])
      assert_equal ad.key, context["key"]
      assert_equal "map", context["page_type"]
      assert_equal map_path, context["page_key"]
      assert_equal "footer", context["placement"]
      assert response.body.index('id="map-quick-actions-list"') < response.body.index('data-product-ad-context-value')
      post "/product_ads/serve", params: { context: ProductAds::Context.token(context) }, headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
      assert_response :success
      assert_includes response.parsed_body["html"], "PR・Yahoo!ショッピング"
      assert_equal "map", AdExposure.order(:id).last.page_type
    end
    get edit_admin_affiliate_ad_path(ad), headers: @headers
    assert_select "input[name='affiliate_ad[page_types][]'][value=map]"
    ENV["PRODUCT_ADS_ENABLED"] = "false"
    get map_path
    assert_select "[data-controller='product-ad']", count: 0
  end

  test "multi product delivery has distinct tokens and preserves Yahoo links without any API call" do
    ad = AffiliateAd.create!(key: "yahoo-multi", ad_type: "yahoo_auto", active: true, placements: ["footer"], optimization_settings: { "display_count" => 2 })
    products = %w[one two].map { |code| product(ad, code) }
    context = ProductAds::Context.token({ "key" => ad.key, "page_type" => "listing", "page_key" => "/areas/test", "category" => "カフェ", "placement" => "footer" })
    with_product_http(->(*) { flunk "Public delivery must not call API or affiliate URL" }) do
      post "/product_ads/serve", params: { context: context }, headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
      assert_response :success
      items = response.parsed_body.fetch("items")
      assert_equal 2, items.size
      assert_equal 2, items.map { |item| item["token"] }.uniq.size
      items.each do |item|
        assert_includes item["html"], "PR・Yahoo!ショッピング"
        assert_includes item["html"], "Webサービス by Yahoo! JAPAN"
        assert_not_includes item["html"], "u1="
      end
      exposures = AdExposure.where(affiliate_ad: ad)
      assert_equal products.map(&:id).sort, exposures.pluck(:ad_product_id).sort
      exposures.each do |exposure|
        resolved = AffiliateClicks::Destination.resolve({ "source" => "exposure", "id" => exposure.uid })
        assert_equal exposure.ad_product.affiliate_url, resolved[:destination]
        assert_equal "yahoo", resolved[:advertiser]
        token = AffiliateClicks::Destination.token({ "source" => "exposure", "id" => exposure.uid, "page" => exposure.page_key, "placement" => exposure.placement })
        post "/affiliate_clicks", params: { token: token }, headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
        assert_response :success
        assert_equal "yahoo", response.parsed_body.dig("dimensions", "ec_site")
        assert_equal "valuecommerce", response.parsed_body.dig("dimensions", "asp")
        assert_equal exposure.ad_product.affiliate_url, response.parsed_body["destination"]
      end
    end
  end
  test "unconfigured articles use only the cross EC default and explicit ads keep their placement" do
    default = AffiliateAd.find_or_initialize_by(key: ProductAds::ArticleDefault::KEY)
    default.update!(ad_type: "ec_auto", active: true, placements: ["footer", "sidebar"], page_types: ["article"])
    manual = AffiliateAd.create!(key: "explicit-article-ad", ad_type: "yahoo_auto", placements: ["manual"])
    article = Article.create!(title: "標準広告の記事", slug: "default-ad-test", published: true, body: "本文のみ")
    get article_path(article)
    assert_response :success
    tokens = Nokogiri::HTML(response.body).css("[data-product-ad-context-value]").map { |node| ProductAds::Context.decode(node["data-product-ad-context-value"]) }
    assert_equal [default.key], tokens.map { |context| context["key"] }
    assert_equal ["sidebar"], tokens.map { |context| context["placement"] }
    assert_select ".article-sidebar .sidebar-box--ad [data-controller='product-ad']", count: 1
    product(default, "article-default")
    AffiliateAd.create!(key: "fixed-higher-priority", url: "https://example.com/ad", priority: 100)
    with_product_http(->(*) { flunk "Article fallback must not call external APIs" }) do
      post "/product_ads/serve", params: { context: ProductAds::Context.token(tokens.first) }, headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
      assert_response :success
      assert_equal default.id, AdExposure.order(:id).last.affiliate_ad_id
      assert_includes response.parsed_body["html"], "PR・Yahoo!ショッピング"
    end
    article.update!(body: "[ad key=explicit-article-ad]")
    get article_path(article)
    tokens = Nokogiri::HTML(response.body).css("[data-product-ad-context-value]").map { |node| ProductAds::Context.decode(node["data-product-ad-context-value"]) }
    assert_equal [manual.key, default.key].sort, tokens.map { |context| context["key"] }.sort
    article.update!(body: "[sidebar_links][sidebar_ad][ad key=explicit-article-ad][/sidebar_ad]")
    get article_path(article)
    tokens = Nokogiri::HTML(response.body).css("[data-product-ad-context-value]").map { |node| ProductAds::Context.decode(node["data-product-ad-context-value"]) }
    assert_equal [manual.key], tokens.map { |context| context["key"] }
    assert_select ".sidebar-links", count: 1
    manual.update!(active: false)
    get article_path(article)
    assert_select "[data-controller='product-ad']", count: 0
    article.update!(body: "[sidebar_links][sidebar_ad][/sidebar_ad]")
    get article_path(article)
    assert_select ".article-sidebar [data-controller='product-ad']", count: 1
    default.update!(active: false)
    article.update!(body: "本文のみ")
    get article_path(article)
    assert_select "[data-controller='product-ad']", count: 0
  end

  test "separate ad keys on one page exclude shared products and run out without duplication" do
    first = AffiliateAd.create!(key: "page-first", ad_type: "yahoo_auto", placements: ["manual"])
    second = AffiliateAd.create!(key: "page-second", ad_type: "ec_auto", placements: ["sidebar"], optimization_settings: { "display_count" => 2 })
    products = %w[a b].map { |code| product(first, code) }
    products.each { |p| second.ad_candidates.create!(ad_product: p) }
    context = ->(ad, placement, page = "/articles/unique") { ProductAds::Context.token({ "key" => ad.key, "page_type" => "article", "page_key" => page, "category" => "カフェ", "placement" => placement }) }
    headers = { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
    post "/product_ads/serve", params: { context: context.call(first, "manual") }, headers: headers
    assert_response :success
    one = response.parsed_body.fetch("token")
    selected = AdExposure.order(:id).last.ad_product_id
    post "/product_ads/serve", params: { context: context.call(second, "sidebar"), exclude_tokens: [one] }, headers: headers
    assert_response :success
    two = response.parsed_body.fetch("token")
    assert_not_equal selected, AdExposure.order(:id).last.ad_product_id
    assert_equal 2, AdExposure.count
    assert_no_difference -> { AdExposure.count } do
      post "/product_ads/serve", params: { context: context.call(second, "sidebar"), exclude_tokens: [one, two] }, headers: headers
      assert_response :no_content
    end
    # Exclusions are page-local and cannot be invented with a raw product ID.
    post "/product_ads/serve", params: { context: context.call(first, "manual", "/articles/other"), exclude_tokens: [one, two, "forged", selected.to_s] }, headers: headers
    assert_response :success
    post "/product_ads/serve", params: { context: context.call(first, "manual"), exclude_tokens: ["forged", selected.to_s] }, headers: headers
    assert_response :success
    post "/product_ads/serve", params: { context: context.call(first, "manual"), exclude_tokens: [one, two] }, headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 another visitor" }
    assert_response :success
  end

  test "identical visible product names are excluded across EC providers" do
    saved = ENV["LINKSHARE_MERCHANT_ID"]
    ENV["LINKSHARE_MERCHANT_ID"] = "999"
    first = AffiliateAd.create!(key: "same-name-yahoo", ad_type: "yahoo_auto", placements: ["manual"])
    second = AffiliateAd.create!(key: "same-name-rakuten", ad_type: "rakuten_auto", placements: ["sidebar"])
    yahoo = product(first, "same")
    yahoo.update!(name: "Portable Case 123")
    rakuten = AdProduct.create!(provider: "linkshare", external_id: "same", merchant_id: "999", name: "Ｐｏｒｔａｂｌｅ　Ｃａｓｅ 123", available: true, expires_at: 1.hour.from_now, image_url: "https://example.com/image.jpg", affiliate_url: "https://click.linksynergy.com/fs-bin/click?id=publisher&mid=999")
    second.ad_candidates.create!(ad_product: rakuten)
    context = ->(ad, placement) { ProductAds::Context.token({ "key" => ad.key, "page_type" => "article", "page_key" => "/articles/same-name", "category" => "カフェ", "placement" => placement }) }
    headers = { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
    post "/product_ads/serve", params: { context: context.call(first, "manual") }, headers: headers
    token = response.parsed_body.fetch("token")
    post "/product_ads/serve", params: { context: context.call(second, "sidebar"), exclude_tokens: [token] }, headers: headers
    assert_response :no_content
  ensure
    saved.nil? ? ENV.delete("LINKSHARE_MERCHANT_ID") : ENV["LINKSHARE_MERCHANT_ID"] = saved
  end

  test "invalid ranges providers and product counts are rejected" do
    ad = AffiliateAd.new(key: "invalid", ad_type: "ec_auto", optimization_settings: { "providers" => [], "price_min" => 200, "price_max" => 100, "display_count" => 9 })
    assert_not ad.valid?
    assert_includes ad.errors.full_messages.join, "利用するECサイト"
    assert_includes ad.errors.full_messages.join, "価格の範囲"
    assert_includes ad.errors.full_messages.join, "display_count"
  end
end
