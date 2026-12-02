require "application_system_test_case"

class SimpleShopRegistrationBrowserTest < ApplicationSystemTestCase
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
  end
  teardown { page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") }

  test "register with three fields without opening optional details" do
    visit new_shop_path
    assert_no_selector "#shop_address"
    fill_in "shop_name", with: "3項目だけのカフェ"
    fill_in "shop_nearest_station", with: "江坂駅"
    select "カフェ", from: "shop_genre"
    click_button "登録する"
    assert_text "この店舗は承認待ちです"
    shop = Shop.find_by!(name: "3項目だけのカフェ")
    assert_nil shop.last_confirmed_on
    assert_nil shop.opening_hours_text.presence
    assert_nil shop.closed_days_text.presence
    assert_equal "unknown", shop.smoking_type
    assert_not shop.approved?
  end

  test "details can be opened and closed without losing optional input" do
    visit new_shop_path
    find("details.shop-registration-details summary").click
    fill_in "shop_address", with: "大阪府吹田市江坂町1-1"
    find("details.shop-registration-details summary").click
    assert_no_selector "#shop_address"
    find("details.shop-registration-details summary").click
    assert_field "shop_address", with: "大阪府吹田市江坂町1-1"
    FileUtils.mkdir_p(Rails.root.join("outputs/simple-registration"))
    find("details.shop-registration-details summary").click
    page.save_screenshot(Rails.root.join("outputs/simple-registration/mobile.png"))
  end
end
