require "application_system_test_case"
require_relative "../support/area_catalog_fixture"

class MapSearchBrowserTest < ApplicationSystemTestCase
  include AreaCatalogFixture

  setup do
    page.driver.browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: true)
    Rails.cache.clear
    setup_area_catalog
    area_shop("小岩カフェ", address: "東京都江戸川区南小岩1-1", station: "小岩駅から100m", latitude: 35.73, longitude: 139.88)
    area_shop("梅田居酒屋", address: "大阪府大阪市北区梅田1-1", station: "東梅田駅", genre: "居酒屋", latitude: 34.70, longitude: 135.49)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
  end

  teardown do
    Rails.cache.clear
    Areas::Indexer.clear_cache!
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "map uses the same mobile controls and area dialog without navigating on selection" do
    visit map_path
    before = page.current_url
    page.execute_script("document.querySelector('#map-search-form').addEventListener('area-picker:selected', event => window.selectedMapArea = event.detail.id)")
    assert_selector "#map-search-form .search-field", count: 5
    assert_selector "#map-search-form input[type='submit'][value='検索']"
    assert_selector "#map-open-now-only"
    find('[data-area-picker-target="trigger"]').click
    find('[data-area-picker-target="query"]').set("小岩")
    assert_selector 'dialog .area-picker__choice', text: "小岩"
    find('dialog .area-picker__choice', text: "小岩", match: :first).click
    assert_no_selector 'dialog[open]'
    assert_selector '[data-area-picker-target="trigger"]', text: "小岩駅"
    assert_equal URI.parse(before).path, URI.parse(page.current_url).path
    assert_equal find('#map-area-id', visible: :all).value,
      URI.decode_www_form(URI.parse(page.current_url).query.to_s).to_h["area_id"]
    assert_not_empty find('#map-area-id', visible: :all).value
    assert_equal find('#map-area-id', visible: :all).value.to_i, page.evaluate_script("window.selectedMapArea")
    assert_equal "", find('#map-station', visible: :all).value
    assert page.evaluate_script("document.querySelector('#map-search-form').getBoundingClientRect().right <= window.innerWidth"), "mobile search form stays within the screen"
    assert page.evaluate_script("document.querySelector('#map-keyword').getBoundingClientRect().top > document.querySelector('#map-smoking-area').getBoundingClientRect().top"), "keyword occupies the next row, as on home"
  end
end
