require "application_system_test_case"
class AffiliateClicksBrowserTest < ApplicationSystemTestCase
  test "hover does not click and trusted click emits GA4 only after local classification" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "ブラウザ計測", address: "大阪市北区梅田1-1", genre: "居酒屋", approved: true,
      last_confirmed_on: Date.current, smoking_area: :all_smoking, smoking_type: :both_ok,
      custom_affiliate_url: "https://example.com/registered-affiliate?a=1&b=%2F")
    original_ua = page.driver.browser.execute_script("return navigator.userAgent")
    page.driver.browser.execute_cdp("Network.setUserAgentOverride", userAgent: original_ua.gsub("HeadlessChrome", "Chrome"))
    visit shop_path(shop)
    assert_selector 'a[data-affiliate-click]'
    # Never navigate to any ASP. Capture window navigation in a local object.
    page.execute_script("window.testEvents = []; window.testNavigations = []; window.open = () => ({ closed: false, location: { replace: url => window.testNavigations.push(url) }, close() {} }); window.gtag = (...args) => { window.testEvents.push(args); args[2]?.event_callback?.() }")
    link = first('a[data-affiliate-click]')
    link.hover
    page.evaluate_async_script("setTimeout(arguments[0], 1200)")
    assert_equal 0, AffiliateClickEvent.where(shop_id: shop.id).count
    assert_equal [], page.evaluate_script("window.testNavigations")
    link.click
    Selenium::WebDriver::Wait.new(timeout: 8).until { AffiliateClickEvent.where(shop_id: shop.id).exists? && page.evaluate_script("window.testNavigations.length") == 1 }
    assert_equal shop.custom_affiliate_url, page.evaluate_script("window.testNavigations[0]")
    event = page.evaluate_script("window.testEvents.find(e => e[1] === 'affiliate_click')")
    assert event
    assert_equal shop.id, event[2]["shop_id"]
    assert_equal "custom", event[2]["advertiser"]
    assert_equal "shop_top", event[2]["placement"]
    assert_equal "/shops/#{shop.id}", event[2]["page_path"]
    link.click
    Selenium::WebDriver::Wait.new(timeout: 8).until { page.evaluate_script("window.testNavigations.length") == 2 }
    assert_equal 1, page.evaluate_script("window.testEvents.filter(e => e[1] === 'affiliate_click').length")
    assert_equal ["estimated_valid", "duplicate"], AffiliateClickEvent.where(shop_id: shop.id).order(:id).pluck(:classification)
  ensure
    page.driver.browser.execute_cdp("Network.setUserAgentOverride", userAgent: original_ua) if original_ua
  end
end
