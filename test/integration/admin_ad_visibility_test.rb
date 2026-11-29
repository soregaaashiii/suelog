require "test_helper"

class AdminAdVisibilityTest < ActionDispatch::IntegrationTest
  test "list visibility controls preserve ad data and hide public sidebar slots" do
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read
    credentials = config.match(/name: "([^"]+)", password: "([^"]+)"/)
    headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
    ad = AffiliateAd.create!(key: "visibility-check", url: "/terms", image_path: "fallbacks/cafe.jpg", active: true)
    article = Article.create!(title: "広告表示確認", slug: "ad-visibility-check", published: true,
      body: "[sidebar_links][sidebar_ad][ad key=visibility-check][/sidebar_ad]<p>本文</p>")
    get admin_affiliate_ads_path, headers: headers
    assert_select "form[action='#{admin_affiliate_ad_path(ad)}'] input[name='affiliate_ad[active]'][value='false']"
    get article_path(article)
    assert_select ".sidebar-box--ad", count: 1
    patch admin_affiliate_ad_path(ad), params: { affiliate_ad: { active: false } }, headers: headers
    assert_redirected_to admin_affiliate_ads_path
    assert_not ad.reload.active?
    assert_equal ["visibility-check", "/terms", "fallbacks/cafe.jpg"], [ad.key, ad.url, ad.image_path]
    follow_redirect!(headers: headers)
    assert_select "button", text: "表示する"
    get article_path(article)
    assert_select ".sidebar-box--ad", count: 0
    assert_select ".sidebar-links", count: 1
    patch admin_affiliate_ad_path(ad), params: { affiliate_ad: { active: true } }, headers: headers
    assert_redirected_to admin_affiliate_ads_path
    assert ad.reload.active?
    get article_path(article)
    assert_select ".sidebar-box--ad", count: 1
  end
end
