require "application_system_test_case"
class ProductAdsBrowserTest < ApplicationSystemTestCase
  test "automated article shortcode loads lazily, measures visibility and hides disabled placements" do
    previous = ENV["PRODUCT_ADS_ENABLED"]
    ENV["PRODUCT_ADS_ENABLED"] = "true"
    Article.update_all(published: false)
    AffiliateAd.update_all(active: false)
    ad = AffiliateAd.create!(key: "browser-product", ad_type: "rakuten_auto", active: true, placements: ["manual"])
    product = AdProduct.create!(external_id: "browser-product", merchant_id: "123", name: "テスト携帯灰皿", affiliate_url: "https://click.linksynergy.com/fs-bin/click?id=publisher&mid=123", image_url: "https://example.com/product.png", available: true, expires_at: 1.hour.from_now, price: 1200)
    ad.ad_candidates.create!(ad_product: product)
    article = Article.create!(title: "商品広告の確認", slug: "automated-product-test", published: true, body: "<p>本文</p>[ad key=browser-product]")
    visit article_path(article)
    assert_selector "[data-controller='product-ad']", visible: :all
    page.execute_script("document.querySelector('[data-controller=product-ad]').scrollIntoView()")
    assert_selector "[data-controller='product-ad'] a", text: "テスト携帯灰皿"
    assert_selector "aside[aria-label='広告']", text: "PR・楽天市場"
    assert_no_selector "a[href*='u1=']"
    # Headless traffic is intentionally excluded in server-side evaluation.
    assert_equal 0, AdDailyMetric.where(affiliate_ad: ad).count
    assert page.evaluate_script("document.querySelector('[data-controller=product-ad] a').getAttribute('rel').includes('sponsored')")
    original_ua = page.evaluate_script("navigator.userAgent")
    page.driver.browser.execute_cdp("Network.setUserAgentOverride", userAgent: original_ua.gsub("HeadlessChrome", "Chrome"))
    visit article_path(article)
    assert_selector "[data-controller='product-ad']", visible: :all
    page.execute_script("document.querySelector('[data-controller=product-ad]').scrollIntoView()")
    assert_selector "[data-controller='product-ad'] a", text: "テスト携帯灰皿"
    Selenium::WebDriver::Wait.new(timeout: 8).until { AdDailyMetric.where(affiliate_ad: ad, level: "site").sum(:viewed) == 1 }
    assert_equal 1, AdDailyMetric.where(affiliate_ad: ad, level: "site").sum(:impressions)
    page.execute_script("window.open = () => ({ closed: false, location: { replace: url => { window.testProductDestination = url } }, close() {} }); window.gtag = (...args) => { window.testAffiliateEvent = args; args[2]?.event_callback?.() }")
    find("[data-controller='product-ad'] a").click
    Selenium::WebDriver::Wait.new(timeout: 8).until { AdDailyMetric.where(affiliate_ad: ad, level: "site").sum(:clicks) == 1 }
    ad.update!(active: false)
    visit article_path(article)
    assert_no_selector "[data-controller='product-ad'] a"
  ensure
    page.driver.browser.execute_cdp("Network.setUserAgentOverride", userAgent: original_ua) if original_ua
    previous.nil? ? ENV.delete("PRODUCT_ADS_ENABLED") : ENV["PRODUCT_ADS_ENABLED"] = previous
  end
end

class EcProductAdsBrowserTest < ApplicationSystemTestCase
  test "sidebar and inline slots load unique products and reset selection after navigation" do
    keys = %w[PRODUCT_ADS_ENABLED VALUECOMMERCE_SID VALUECOMMERCE_PID]
    saved = ENV.to_h.slice(*keys)
    ENV.update("PRODUCT_ADS_ENABLED" => "true", "VALUECOMMERCE_SID" => "123", "VALUECOMMERCE_PID" => "456")
    AffiliateAd.update_all(active: false)
    ad = AffiliateAd.create!(key: ProductAds::ArticleDefault::KEY, ad_type: "ec_auto", active: true, placements: ["sidebar"], page_types: ["article"], optimization_settings: { "display_count" => 2 })
    inline = AffiliateAd.create!(key: "inline-extra", ad_type: "yahoo_auto", active: true, placements: ["manual"], optimization_settings: { "display_count" => 2 })
    %w[one two three].each do |code|
      product = AdProduct.create!(provider: "yahoo", external_id: code, merchant_id: "456", name: "Yahoo商品#{code}", affiliate_url: "https://ck.jp.ap.valuecommerce.com/servlet/referral?sid=123&pid=456&vc_url=https%3A%2F%2Fstore.shopping.yahoo.co.jp%2Fshop%2F#{code}.html", image_url: "https://example.com/product.png", available: true, expires_at: 1.hour.from_now, price: 1200)
      ad.ad_candidates.create!(ad_product: product)
      inline.ad_candidates.create!(ad_product: product)
    end
    article = Article.create!(title: "Yahoo商品確認", slug: "yahoo-product-test", published: true, body: "[sidebar_links]<p>サイドバー広告未指定の記事</p>[ad key=inline-extra]")
    visit article_path(article)
    assert_selector "[data-controller='product-ad']", visible: :all
    page.execute_script("document.querySelector('[data-controller=product-ad]').scrollIntoView()")
    assert_selector "[data-product-ad-link]", count: 3
    assert_selector ".article-sidebar [data-product-ad-link]"
    assert_equal 3, AdExposure.distinct.count(:ad_product_id)
    assert_equal ["sidebar"], AdExposure.where(affiliate_ad: ad).distinct.pluck(:placement)
    assert_selector "aside[aria-label='広告']", text: "PR・Yahoo!ショッピング", count: 3
    assert_equal 3, AdExposure.count
    assert page.evaluate_script("[...document.querySelectorAll('[data-product-ad-link]')].every(a => new URL(a.href).pathname === '/affiliate_clicks')")
    assert page.evaluate_script("[...document.querySelectorAll('a[href=\"https://developer.yahoo.co.jp/sitemap/\"]')].every(a => !a.closest('[data-affiliate-click-url]'))")
    assert_equal 0, AffiliateClickEvent.where(affiliate_ad_id: ad.id).count
    visit article_path(article)
    assert_selector "[data-product-ad-link]", count: 3
    assert_equal 6, AdExposure.count
  ensure
    keys&.each { |key| saved.key?(key) ? ENV[key] = saved[key] : ENV.delete(key) }
  end
end
