require "application_system_test_case"
require_relative "../support/shop_discovery_navigation_helpers"

class ShopDiscoveryContentSystemTest < ApplicationSystemTestCase
  include ShopDiscoveryNavigationHelpers
  setup { seed_discovery_navigation }

  test "mobile attribute comparison scrolls within the page and parent links navigate" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    visit "/areas/suita/equipment/all-you-can-drink"
    assert_selector "h1", text: "吹田市の飲み放題のある喫煙可能店舗"
    assert_selector ".geo-comparison tbody tr", count: 10
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    assert page.evaluate_script("(() => { const e = document.querySelector('.geo-comparison [role=region]'); return e.scrollWidth > e.clientWidth; })()")
    page.execute_script("document.querySelector('.geo-comparison').scrollIntoView()")
    page.save_screenshot(Rails.root.join("tmp/seo-discovery-mobile.png"))
    within("nav[aria-label='地域・ジャンルの一覧に戻る']") { click_link "吹田市の店舗一覧" }
    assert_selector "h1", text: "吹田市で喫煙できる店"
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
