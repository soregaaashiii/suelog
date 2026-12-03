require "application_system_test_case"
require_relative "../support/area_catalog_fixture"
require_relative "../support/genre_catalog_fixture"

class SimpleShopRegistrationBrowserTest < ApplicationSystemTestCase
  include AreaCatalogFixture
  include GenreCatalogFixture
  setup do
    page.driver.browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: true)
    setup_area_catalog
    setup_genre_catalog
    @station = area_node("station:江坂", "江坂駅", "station")
    Areas::Graph.rebuild!
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
  end
  teardown { page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") }

  test "register with three fields without opening optional details" do
    visit new_shop_path
    assert_no_selector "#shop_address"
    fill_in "shop_name", with: "3項目だけのカフェ"
    find('[data-area-picker-target="trigger"]').click
    find('[data-area-picker-target="query"]').set("江坂")
    assert_selector 'dialog .area-picker__choice', text: "江坂駅"
    find('dialog .area-picker__choice', text: "江坂駅", match: :first).click
    assert_no_selector 'dialog[open]'
    find('[data-area-picker-target="trigger"]').click
    find('[data-area-picker-target="breadcrumbs"] button', text: "全国").click
    assert_selector '[data-area-picker-target="recent"] button', text: "江坂駅"
    find('[data-area-picker-target="recent"] button', text: "江坂駅").click
    assert_no_selector 'dialog[open]'
    find('[data-genre-picker-target="trigger"]').click
    assert_selector '[data-genre-picker-target="choices"] .genre-choice-icon', minimum: 1
    assert_selector '[data-genre-picker-target="apply"][disabled]', text: "ジャンルを選択してください"
    FileUtils.mkdir_p(Rails.root.join("outputs/simple-registration"))
    page.save_screenshot(Rails.root.join("outputs/simple-registration/genre-picker.png"))
    find('[data-genre-picker-target="query"]').set("カフェ")
    assert_selector 'dialog .area-picker__choice', text: "カフェ"
    find('dialog .area-picker__choice', text: "カフェ", match: :first).click
    assert_no_selector 'dialog[open]'
    assert_equal "/shops", URI.parse(find('#shop-form')['action']).path
    assert_equal "カフェ", find('#shop_genre', visible: :all).value
    click_button "登録する"
    assert_text "この店舗は承認待ちです"
    shop = Shop.find_by!(name: "3項目だけのカフェ")
    assert_nil shop.last_confirmed_on
    assert_nil shop.opening_hours_text.presence
    assert_nil shop.closed_days_text.presence
    assert_equal "unknown", shop.smoking_type
    assert_not shop.approved?
    assert_equal "江坂駅", shop.nearest_station
    assert_equal "カフェ", shop.genre
  end

  test "hours can be copied and pasted to one day or applied to all days" do
    visit new_shop_path
    find("details.shop-registration-details summary").click
    monday = find('[data-hours-row="mon"]')
    tuesday = find('[data-hours-row="tue"]')
    wednesday = find('[data-hours-row="wed"]')
    assert_equal ["コピー", "ペースト", "他の日に反映"], monday.all("button").map(&:text)
    assert monday.find('[data-paste-hours]').disabled?
    monday.find('[data-hours-start1]').select("11:30")
    monday.find('[data-hours-end1]').select("15:00")
    monday.find('[data-hours-start2]').select("17:00")
    monday.find('[data-hours-end2]').select("23:00")
    monday.find('[data-smoking-start]').select("18:00")
    monday.find('[data-smoking-end]').select("23:00")
    monday.click_button "コピー", exact: true
    assert_no_selector '[data-paste-hours][disabled]'
    assert monday.find('[data-hours-open]').checked?
    monday.find('[data-hours-start1]').select("12:00")
    tuesday.click_button "ペースト", exact: true
    assert_equal "11:30", tuesday.find('[data-hours-start1]').value
    assert_equal "17:00", tuesday.find('[data-hours-start2]').value
    assert_equal "18:00", tuesday.find('[data-smoking-start]').value
    assert_not tuesday.find('[data-smoking-same]').checked?
    assert_equal "", wednesday.find('[data-hours-start1]').value
    assert_match "火 11:30-15:00, 17:00-23:00（喫煙可：18:00-23:00）",
      find('#shop_opening_hours_text', visible: :all).value
    positions = monday.all("button").map { |button| button.native.rect.y }
    assert positions.each_cons(2).all? { |a, b| a < b }
    tuesday.click_button "他の日に反映", exact: true
    assert_equal "11:30", wednesday.find('[data-hours-start1]').value
    assert_equal "18:00", wednesday.find('[data-smoking-start]').value
    FileUtils.mkdir_p(Rails.root.join("outputs/simple-registration"))
    monday.scroll_to(:center)
    page.save_screenshot(Rails.root.join("outputs/simple-registration/hours-copy-paste.png"))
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
  test "unknown station can be supplied in the picker and missing choices open the required picker" do
    visit new_shop_path
    fill_in "shop_name", with: "未掲載の駅のカフェ"
    click_button "登録する"
    assert_selector '[data-area-picker-target="dialog"][open]'
    find('[data-area-picker-target="query"]').set("新しい駅名")
    assert_selector 'dialog button', text: "候補にない駅名「新しい駅名」を登録する"
    find('dialog button', text: "候補にない駅名「新しい駅名」を登録する").click
    assert_no_selector 'dialog[open]'
    click_button "登録する"
    assert_selector '[data-genre-picker-target="dialog"][open]'
    find('[data-genre-picker-target="query"]').set("カフェ")
    assert_selector 'dialog .area-picker__choice', text: "カフェ"
    find('dialog .area-picker__choice', text: "カフェ", match: :first).click
    find('[data-area-picker-target="trigger"]').click
    page.send_keys(:escape)
    assert_equal "新しい駅名", find('#shop_nearest_station', visible: :all).value
    click_button "登録する"
    assert_text "この店舗は承認待ちです"
    assert_equal "新しい駅名", Shop.find_by!(name: "未掲載の駅のカフェ").nearest_station
  end

end
