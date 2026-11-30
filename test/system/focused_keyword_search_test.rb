require "application_system_test_case"
require_relative "../support/area_catalog_fixture"

class KeywordSearchBrowserTest < ApplicationSystemTestCase
  include AreaCatalogFixture
  setup do
    setup_area_catalog
    @shop = area_shop("小岩カフェ", address: "東京都江戸川区南小岩1-1", station: "小岩駅", genre: "カフェ")
  end
  teardown { Areas::Indexer.clear_cache! }

  def search_input = find('form.search-form input[name="q"]')
  def search_button = find('form.search-form input[type="submit"]')
  def assert_search_query(expected)
    Selenium::WebDriver::Wait.new(timeout: 5).until { URI.decode_www_form(URI.parse(page.current_url).query.to_s).to_h["q"] == expected }
    assert_selector '.shop-card', text: "小岩カフェ"
  end

  test "one tap searches the focused keyword even if dismissing the keyboard moves the button" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    visit root_path(area_id: @edogawa.id, genre: "カフェ", smoking_area: "all_smoking", smoking_type: "both_ok", sort: "newest")
    search_input.set("小岩")
    assert_equal "q", page.evaluate_script('document.activeElement.name')
    # Reproduce the layout change caused by dismissing a mobile keyboard between
    # pointer down and click. The first tap must still carry out its intended search.
    page.execute_script(<<~JS)
      const field = document.querySelector('form.search-form input[name="q"]');
      field.addEventListener('blur', () => {
        document.querySelector('form.search-form input[type="submit"]').style.transform = 'translateX(-120px)';
      }, { once: true });
    JS
    search_button.click
    assert_search_query("小岩")
    params = URI.decode_www_form(URI.parse(page.current_url).query).to_h
    assert_equal @edogawa.id.to_s, params["area_id"]
    assert_equal "カフェ", params["genre"]
    assert_equal "all_smoking", params["smoking_area"]
    assert_equal "both_ok", params["smoking_type"]
    assert_equal "newest", params["sort"]
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "clicking search commits a live Japanese composition and submits only once" do
    visit root_path
    search_input.click
    page.execute_script(<<~JS)
      sessionStorage.setItem('keyword-search-submits', '0');
      document.querySelector('form.search-form').addEventListener('submit', () => {
        sessionStorage.setItem('keyword-search-submits', String(Number(sessionStorage.getItem('keyword-search-submits')) + 1));
      });
    JS
    page.driver.browser.execute_cdp("Input.imeSetComposition", text: "小岩", selectionStart: 2, selectionEnd: 2)
    assert_equal "小岩", search_input.value
    page.execute_script(<<~JS)
      const button = document.querySelector('form.search-form input[type="submit"]');
      button.click(); button.click();
    JS
    assert_search_query("小岩")
    assert_equal "1", page.evaluate_script("sessionStorage.getItem('keyword-search-submits')")
  end
  test "enter still searches from a focused keyword without an extra blur" do
    visit root_path
    search_input.set("小岩")
    search_input.send_keys(:enter)
    assert_search_query("小岩")
  end

end
