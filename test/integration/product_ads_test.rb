require "test_helper"
require_relative "../support/product_ad_http_stub"
class ProductAdsTest < ActionDispatch::IntegrationTest
  include ProductAdHttpStub
  setup do
    @enabled = ENV["PRODUCT_ADS_ENABLED"]
    ENV["PRODUCT_ADS_ENABLED"] = "true"
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(config[1], config[2]), "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
  end
  teardown { @enabled.nil? ? ENV.delete("PRODUCT_ADS_ENABLED") : ENV["PRODUCT_ADS_ENABLED"] = @enabled }
  test "existing advertisement management creates automated ads and validates settings" do
    post admin_affiliate_ads_path, headers: @headers, params: { affiliate_ad: { key: "automatic-integration", ad_type: "rakuten_auto", active: true, placements: ["", "footer"], page_types: ["shop", "article"], devices: ["mobile", "desktop"], settings_json: JSON.generate(ProductAds::Settings::DEFAULTS) } }
    assert_redirected_to admin_affiliate_ads_path
    ad = AffiliateAd.find_by!(key: "automatic-integration")
    assert_equal ["footer"], ad.placements
    get edit_admin_affiliate_ad_path(ad), headers: @headers
    assert_response :success
    assert_select "h2", text: /楽天市場・自動最適化/
    assert_select "form[action='#{product_admin_affiliate_ad_path(ad)}']"
    get admin_affiliate_ads_path, headers: @headers
    assert_response :success
    assert_select "span", text: /⟳ 楽天市場・自動最適化/
    patch admin_affiliate_ad_path(ad), headers: @headers, params: { affiliate_ad: { settings_json: "bad json" } }
    assert_response :unprocessable_entity
    assert ad.reload.optimization_settings.is_a?(Hash)
  end
  test "article shortcode retains signed automated placeholder" do
    ad = AffiliateAd.create!(key: "article-auto", ad_type: "rakuten_auto", active: true, placements: ["manual"])
    article = Article.create!(title: "広告本文", slug: "article-ad-render", published: true, body: "[ad key=article-auto]")
    get article_path(article)
    html = controller.view_context.send(:render_ad_key_shortcode, ad.key)
    assert_includes html, 'data-controller="product-ad"'
    assert_select "[data-controller='product-ad']"
  end
  test "signed internal endpoint renders PR and safe links without calling provider APIs" do
    ad = AffiliateAd.create!(key: "automatic-public", ad_type: "rakuten_auto", active: true, placements: ["footer"])
    product = AdProduct.create!(external_id: "public-product", merchant_id: "123", name: "携帯灰皿", affiliate_url: "https://click.linksynergy.com/fs-bin/click?id=publisher&mid=123", image_url: "https://example.com/image.png", available: true, expires_at: 2.hours.from_now)
    ad.ad_candidates.create!(ad_product: product)
    token = ProductAds::Context.token({ "page_type" => "shop", "page_key" => "/shops/1", "category" => "カフェ", "placement" => "footer" })
    with_product_http(->(*) { flunk "Public delivery must not call external API" }) do
      post "/product_ads/serve", params: { context: token }, headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
      assert_response :success
      assert_equal "private, no-store", response.headers["Cache-Control"]
      data = response.parsed_body
      assert_includes data["html"], "PR・楽天市場"
      assert_includes data["html"], "sponsored nofollow noopener"
      assert_not_includes data["html"], "u1="
      post "/product_ads/events", params: { token: data["token"], kind: "display" }, headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 browser" }
      assert_response :success
      assert_equal true, response.parsed_body["accepted"]
      assert_equal product.id, response.parsed_body.dig("dimensions", "ad_product_id")
    end
    post "/product_ads/serve", params: { context: "forged" }
    assert_response :no_content
  end
end
