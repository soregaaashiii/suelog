require "application_system_test_case"

class ShopMapTest < ApplicationSystemTestCase
  test "Google map fills its container on desktop and mobile" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "店舗地図の高さ確認", address: "大阪市北区梅田1-1", genre: "カフェ", last_confirmed_on: Date.current, approved: true, smoking_area: :all_smoking, smoking_type: :both_ok)
    shop.update_columns(latitude: 34.7025, longitude: 135.4959)
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: ["*://www.google.com/maps*", "*://maps.google.com/maps*"])
    [1280, 390].each do |width|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 900, deviceScaleFactor: 1, mobile: width < 640)
      visit shop_path(shop)
      assert_selector ".shop-show__map iframe[loading=eager]"
      bounds = page.evaluate_script(<<~JS)
        (() => {
          const frame = document.querySelector('.shop-show__map iframe');
          const box = frame.parentElement;
          return { frameHeight: frame.getBoundingClientRect().height, boxHeight: box.clientHeight,
            frameWidth: frame.getBoundingClientRect().width, boxWidth: box.clientWidth };
        })()
      JS
      assert_operator bounds["frameHeight"], :>=, 300
      assert_in_delta bounds["boxHeight"], bounds["frameHeight"], 1
      assert_in_delta bounds["boxWidth"], bounds["frameWidth"], 1
    end
  ensure
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [])
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
