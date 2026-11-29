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
