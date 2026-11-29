require "test_helper"
class AffiliateClicksTest < ActionDispatch::IntegrationTest
  UA = { "HTTP_USER_AGENT" => "Mozilla/5.0 Chrome/138.0.0.0 Safari/537.36" }.freeze
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    @shop = Shop.create!(name: "計測店舗", address: "大阪市北区梅田1-1", genre: "居酒屋", approved: true,
      last_confirmed_on: Date.current, smoking_area: :all_smoking, smoking_type: :both_ok,
      gurunavi_url: "https://r.gnavi.co.jp/test123/", gurunavi_affiliate_url: "https://click.linksynergy.com/deeplink?id=publisher&mid=47268&murl=https%3A%2F%2Fr.gnavi.co.jp%2Ftest123%2F")
    @context = { source: "shop", id: @shop.id, provider: "gurunavi", page: "/shops/#{@shop.id}", placement: "shop_booking" }
    @token = AffiliateClicks::Destination.token(@context)
  end
  test "server preserves exact registered tracking URL and records anonymized dimensions" do
    assert_difference "AffiliateClickEvent.count", 1 do
      assert_difference "ShopClick.count", 1 do
        post affiliate_click_path, params: { token: @token, target_url: "https://evil.example" }, headers: UA
        assert_response :success
      end
    end
    result = response.parsed_body
    assert_equal @shop.gurunavi_affiliate_url, result["destination"]
    assert_equal true, result["eligible"]
    assert_equal "gurunavi", result.dig("dimensions", "advertiser")
    assert_equal @shop.id, result.dig("dimensions", "shop_id")
    assert_equal "shop_booking", result.dig("dimensions", "placement")
    event = AffiliateClickEvent.last
    assert_equal "estimated_valid", event.classification
    assert_match(/\A[0-9a-f]{64}\z/, event.identity_hash)
    assert_equal "private, no-store", response.headers["Cache-Control"]
    assert_nil response.headers["Location"] # No test follows a real ASP URL.
  end
  test "HEAD prefetch and explicit bots are recorded but never redirected" do
    [[:head, UA], [:get, UA.merge("HTTP_SEC_PURPOSE" => "prefetch;prerender")],
     [:get, UA.merge("HTTP_X_SEC_PURPOSE" => "prefetch")], [:get, UA.merge("HTTP_SEC_FETCH_DEST" => "image")], [:get, { "HTTP_USER_AGENT" => "Googlebot" }]].each do |method, headers|
      public_send(method, affiliate_click_path(token: @token), headers: headers)
      assert_response :no_content
      assert_nil response.headers["Location"]
      assert_equal "blocked", AffiliateClickEvent.last.classification
      assert_equal false, AffiliateClickEvent.last.forwarded
    end
    assert_equal 0, @shop.shop_clicks.count
  end
  test "duplicates and suspected automation can navigate but do not count as effective" do
    2.times { post affiliate_click_path, params: { token: @token }, headers: UA }
    assert_equal false, response.parsed_body["eligible"]
    assert_equal "duplicate", AffiliateClickEvent.last.classification
    assert_equal @shop.gurunavi_affiliate_url, response.parsed_body["destination"]
    post affiliate_click_path, params: { token: @token }, headers: { "HTTP_USER_AGENT" => "HeadlessChrome/138.0" }
    assert_response :success
    assert_equal "bot_suspected", AffiliateClickEvent.last.classification
    assert_equal false, response.parsed_body["eligible"]
    assert_equal 1, @shop.shop_clicks.count
  end
  test "forged tokens arbitrary legacy URLs hidden providers and changed registrations cannot open redirect" do
    get affiliate_click_path(token: "forged"), headers: UA
    assert_response :not_found
    get track_click_shop_path(@shop, kind: "affiliate_click", target_url: "https://evil.example"), headers: UA
    assert_response :not_found
    get track_click_shop_path(@shop, kind: "map_click", target_url: @shop.gurunavi_affiliate_url), headers: UA
    assert_redirected_to shop_path(@shop)
    @shop.update_columns(gurunavi_affiliate_url: "https://click.linksynergy.com/deeplink?id=new&mid=47268&murl=registered")
    get affiliate_click_path(token: @token), headers: UA
    assert_redirected_to @shop.reload.gurunavi_affiliate_url
    @shop.update_columns(approved: false)
    get affiliate_click_path(token: @token), headers: UA
    assert_response :not_found
  end
  test "legacy registered URLs use current affiliate URL and block speculative requests" do
    get track_click_shop_path(@shop, kind: "affiliate_click", target_url: @shop.gurunavi_url), headers: UA
    assert_redirected_to @shop.gurunavi_affiliate_url
    get track_click_shop_path(@shop, kind: "affiliate_click", target_url: @shop.gurunavi_url), headers: UA.merge("HTTP_PURPOSE" => "prefetch")
    assert_response :no_content
    assert_equal "prefetch", AffiliateClickEvent.last.reasons.first
  end
  test "fixed ads and persisted inline article ads use server data" do
    ad = AffiliateAd.create!(key: "measure-ad", advertiser_name: "テスト広告主", active: true, url: "https://example.com/affiliate?a=1&b=%2F", image_path: "/favicon.png")
    article_ad = Article.create!(title: "固定広告", slug: "click-fixed-ad", published: true, body: "[ad key=measure-ad]")
    get article_path(article_ad), headers: UA
    assert_select '[data-affiliate-click-url] a[rel*="sponsored"]' do |links|
      assert_equal ad.url, links.first["href"]
      assert_nil links.first["data-affiliate-click"]
    end
    token = AffiliateClicks::Destination.token(source: "ad", id: ad.id, page: "/articles/example", placement: "article_ad")
    get affiliate_click_path(token: token), headers: UA
    assert_redirected_to ad.url
    assert_equal "テスト広告主", AffiliateClickEvent.last.advertiser
    ad.update!(active: false)
    get affiliate_click_path(token: token), headers: UA
    assert_response :not_found
    article = Article.create!(title: "広告テスト", slug: "click-inline-test", published: true, body: "[ad image=/favicon.png url=https://example.com/inline?a=1&b=2]")
    token = AffiliateClicks::Destination.token(source: "article", id: article.id, digest: Digest::SHA256.hexdigest("https://example.com/inline?a=1&b=2"), page: "/articles/#{article.slug}", placement: "article_ad")
    get affiliate_click_path(token: token), headers: UA
    assert_redirected_to "https://example.com/inline?a=1&b=2"
    article.update!(body: "removed")
    get affiliate_click_path(token: token), headers: UA
    assert_response :not_found
  end
  test "store buttons disable turbo and use server-signed references" do
    get shop_path(@shop), headers: UA
    assert_response :success
    assert_select 'a[data-affiliate-click][data-turbo="false"][data-turbo-prefetch="false"][href^="/affiliate_clicks?"]', minimum: 1
    assert_not_includes response.body, 'kind=affiliate_click'
  end
  test "administrators are excluded and dashboard shows historical data as unknown" do
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    headers = UA.merge("HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(config[1], config[2]))
    get admin_affiliate_ads_path, headers: headers
    assert_response :success
    assert_includes response.body, "旧計測の判定不能"
    post affiliate_click_path, params: { token: @token }, headers: UA
    assert_response :success
    assert_equal "administrator", AffiliateClickEvent.last.classification
    assert_equal false, response.parsed_body["eligible"]
    assert_equal @shop.gurunavi_affiliate_url, response.parsed_body["destination"]
    get admin_affiliate_ads_path, headers: headers
    assert_response :success
    assert_includes response.body, "administrator"
    assert_includes response.body, "管理者・計測除外端末"
  end
  test "product click metrics require the common endpoint and exclude blocked or duplicate traffic" do
    enabled = ENV["PRODUCT_ADS_ENABLED"]
    ENV["PRODUCT_ADS_ENABLED"] = "true"
    ad = AffiliateAd.create!(key: "measure-product", active: true, ad_type: "rakuten_auto")
    product = AdProduct.create!(external_id: "measure-product", merchant_id: "123", name: "test", affiliate_url: "https://click.linksynergy.com/fs-bin/click?id=publisher&mid=123", image_url: "https://example.com/a.png", available: true, expires_at: 1.hour.from_now)
    exposure = AdExposure.create!(uid: SecureRandom.hex(16), affiliate_ad: ad, ad_product: product, page_key: "/shops/#{@shop.id}", page_type: "shop", category_key: "shop:居酒屋", placement: "footer", device: "desktop", identity_hash: "not-the-browser", eligible: true)
    token = AffiliateClicks::Destination.token(source: "exposure", id: exposure.uid, page: exposure.page_key, placement: "footer")
    get affiliate_click_path(token: token), headers: UA.merge("HTTP_PURPOSE" => "prefetch")
    assert_response :no_content
    assert_nil exposure.reload.clicked_at
    # Match the anonymous identity a real delivery would have issued.
    request = ActionDispatch::Request.new({ "REMOTE_ADDR" => "127.0.0.1", "HTTP_USER_AGENT" => UA["HTTP_USER_AGENT"] })
    exposure.update!(identity_hash: AffiliateClicks::Traffic.identity(request))
    2.times { post affiliate_click_path, params: { token: token }, headers: UA }
    assert exposure.reload.clicked_at
    assert_equal [1], AdDailyMetric.where(affiliate_ad: ad).pluck(:clicks).uniq
    event_token = Rails.application.message_verifier("product-ad-event").generate(exposure.uid, purpose: "event")
    post "/product_ads/events", params: { token: event_token, kind: "click" }, headers: UA
    assert_equal false, response.parsed_body["accepted"]
  ensure
    enabled.nil? ? ENV.delete("PRODUCT_ADS_ENABLED") : ENV["PRODUCT_ADS_ENABLED"] = enabled
  end
end
