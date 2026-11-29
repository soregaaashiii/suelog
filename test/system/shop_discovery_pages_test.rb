require "application_system_test_case"

class ShopDiscoveryPagesTest < ApplicationSystemTestCase
  test "discovery pages retain listing cards filters and responsive layout" do
    Shop.update_all(approved: false)
    Article.update_all(published: false)
    Rails.cache.clear
    now = Time.current
    Shop.insert_all!((1..11).map do |i|
      { name: "ドトールコーヒーショップ 梅田#{i}店", area: "梅田", address: "大阪府大阪市北区梅田1-1", nearest_station: "大阪駅から100m", genre: "カフェ",
        approved: true, on_hold: false, smoking_area: 1, smoking_type: 0, smoking_unverified: false, last_confirmed_on: Date.current, created_at: now, updated_at: now }
    end)
    [1280, 390].each do |width|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 900, deviceScaleFactor: 1, mobile: width < 640)
      visit '/areas'
      click_link 'ドトールの喫煙可能店舗'
      assert_current_path '/chains/doutor'
      assert_selector 'h1', text: 'ドトールの喫煙可能店舗'
      assert_selector '.shop-card', count: 11
      assert_selector '.shop-card__img'
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
      page.driver.browser.execute_async_script("const done=arguments[0]; document.documentElement.style.scrollBehavior='auto'; document.querySelector('.geo-context').scrollIntoView(); requestAnimationFrame(() => requestAnimationFrame(done));")
      page.save_screenshot(Rails.root.join("tmp/discovery-#{width}.png"))
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
