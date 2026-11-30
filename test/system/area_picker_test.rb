require "application_system_test_case"
require_relative "../support/area_catalog_fixture"
class AreaPickerBrowserTest < ApplicationSystemTestCase
  include AreaCatalogFixture
  setup do
    page.driver.browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: true)
    setup_area_catalog
    @shop = area_shop("小岩カフェ", address: "東京都江戸川区南小岩1-1", station: "小岩駅から100m")
    @other = area_shop("梅田居酒屋", address: "大阪府大阪市北区梅田1-1", station: "東梅田駅", genre: "居酒屋")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
  end
  teardown { Areas::Indexer.clear_cache!; page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") }
  def open_picker
    find('[data-area-picker-target="trigger"]').click
    assert_selector 'dialog[open]'
  end
  def search_station(name)
    find('[data-area-picker-target="query"]').set(name)
    assert_selector 'dialog .area-picker__choice', text: name
    find('dialog .area-picker__choice', text: name, match: :first).click
    assert_no_selector 'dialog[open]'
  end
  def submit_area
    id = find('.area-picker input[name="area_id"]', visible: :all).value
    find('form.search-form [type="submit"]').click
    Selenium::WebDriver::Wait.new(timeout: 8).until { URI.decode_www_form(URI.parse(page.current_url).query.to_s).to_h["area_id"] == id }
  end
  test "known station can be selected directly without submitting or resetting any other filter" do
    visit root_path(q: "小岩", genre: "カフェ", smoking_area: "all_smoking", smoking_type: "both_ok", sort: "newest")
    before = page.current_url
    open_picker
    search_station("小岩")
    assert_equal before, page.current_url
    assert_field "q", with: "小岩"
    assert_equal "カフェ", find('.genre-picker input[name="genre"]', visible: :all).value
    assert_select("smoking_area", selected: "席で喫煙可")
    assert_select("smoking_type", selected: "紙・加熱式OK")
    assert_selector '[data-area-picker-target="trigger"]', text: "小岩駅"
    submit_area
    assert_selector '.shop-card', text: "小岩カフェ"
    assert_selector '.shop-card', count: 1
    assert_match(/area_id=\d+/, page.current_url)
    page.refresh
    assert_selector '[data-area-picker-target="trigger"]', text: "小岩駅"
    assert_field "q", with: "小岩"
    assert_match(/sort=newest/, page.current_url)
  end
  test "broad region browsing skips the only administrative choice and offers city wide selection" do
    visit root_path
    assert_selector '[data-area-picker-target="trigger"]', text: "エリア・駅を選ぶ"
    open_picker
    find('[data-area-picker-target="choices"] button', text: "テスト地方").click
    find('[data-area-picker-target="choices"] button', text: "大阪府").click
    assert_selector '[data-area-picker-target="apply"]', text: "大阪市北区全体を選ぶ"
    assert_selector '[data-area-picker-target="breadcrumbs"]', text: "大阪府"
    find('[data-area-picker-target="apply"]').click
    assert_no_selector 'dialog[open]'
    assert_equal @kita.id.to_s, find('.area-picker input[name="area_id"]', visible: :all).value
    assert_no_match(/area_id=/, page.current_url)
    submit_area
    assert_selector '.shop-card', text: "梅田居酒屋"
    assert_selector '.shop-card', count: 1
  end
  test "popular and recent areas are one tap and mobile sheet stays inside viewport" do
    visit root_path
    open_picker
    find('[data-area-picker-target="popular"] button', text: "梅田・大阪駅周辺").click
    assert_selector 'dialog[open]'
    assert_selector '[data-area-picker-target="apply"]', text: "梅田・大阪駅周辺全体を選ぶ"
    assert_selector '[data-area-picker-target="choices"] button', text: "東梅田"
    find('[data-area-picker-target="apply"]').click
    assert_no_selector 'dialog[open]'
    visit root_path
    open_picker
    assert_selector '[data-area-picker-target="recent"] button', text: "梅田・大阪駅周辺"
    bounds = page.evaluate_script("(() => { const d=document.querySelector('dialog[open]').getBoundingClientRect();return {left:d.left,right:d.right,bottom:d.bottom,width:innerWidth,height:innerHeight} })()")
    assert_operator bounds["left"], :>=, 0
    assert_operator bounds["right"], :<=, bounds["width"]
    assert_operator bounds["bottom"], :<=, bounds["height"]
    assert_operator first('.area-picker__choice').rect.height, :>=, 44
    FileUtils.mkdir_p(Rails.root.join("outputs/area-search"))
    page.save_screenshot(Rails.root.join("outputs/area-search/area-picker-mobile.png"))
    find('[data-area-picker-target="recent"] button', text: "梅田・大阪駅周辺").click
    assert_selector '[data-area-picker-target="choices"] button', text: "東梅田"
    find('[data-area-picker-target="apply"]').click
    assert_no_selector 'dialog[open]'
    assert_selector '[data-area-picker-target="trigger"]', text: "梅田・大阪駅周辺"
  end
  test "a popular shortcut returns directly to popular choices after search and reload" do
    visit root_path
    open_picker
    find('[data-area-picker-target="popular"] button', text: "梅田・大阪駅周辺").click
    assert_selector 'dialog[open]'
    assert_selector '[data-area-picker-target="apply"]', text: "梅田・大阪駅周辺全体を選ぶ"
    assert_selector '[data-area-picker-target="choices"] button', text: "東梅田"
    find('[data-area-picker-target="apply"]').click
    submit_area
    page.refresh
    open_picker
    breadcrumbs = '[data-area-picker-target="breadcrumbs"]'
    assert_selector "#{breadcrumbs} button", text: "梅田・大阪駅周辺"
    assert_no_selector "#{breadcrumbs} button", text: "大阪市北区"
    find("#{breadcrumbs} button", text: "戻る").click
    assert_selector '[data-area-picker-target="popular"] button', text: "梅田・大阪駅周辺"
    assert_selector '[data-area-picker-target="choicesTitle"]', text: "地域から探す"
  end
  test "popular area continues to its station in the same dialog without applying the parent" do
    visit root_path(q: "維持する文字", smoking_type: "both_ok")
    open_picker
    find('[data-area-picker-target="popular"] button', text: "梅田・大阪駅周辺").click
    assert_selector '[data-area-picker-target="choices"] button', text: "東梅田"
    assert_equal "", find('.area-picker input[name="area_id"]', visible: :all).value
    find('[data-area-picker-target="breadcrumbs"] button', text: "戻る").click
    assert_selector '[data-area-picker-target="popular"] button', text: "梅田・大阪駅周辺"
    find('[data-area-picker-target="popular"] button', text: "梅田・大阪駅周辺").click
    find('[data-area-picker-target="choices"] button', text: "東梅田").click
    assert_no_selector 'dialog[open]'
    assert_selector '[data-area-picker-target="trigger"]', text: "東梅田駅"
    assert_field "q", with: "維持する文字"
    assert_equal "both_ok", find('select[name="smoking_type"]').value
  end
  test "escape cancels changes and browser back restores the selected area" do
    visit root_path
    open_picker
    search_station("小岩")
    submit_area
    first_url = page.current_url
    open_picker
    find('[data-area-picker-target="query"]').set("東梅田")
    assert_selector 'dialog .area-picker__choice', text: "東梅田"
    page.send_keys(:escape)
    assert_no_selector 'dialog[open]'
    assert_selector '[data-area-picker-target="trigger"]', text: "小岩駅"
    assert_equal first_url, page.current_url
    open_picker
    search_station("東梅田")
    submit_area
    assert_selector '.shop-card', text: "梅田居酒屋"
    page.go_back
    assert_selector '[data-area-picker-target="trigger"]', text: "小岩駅"
    assert_selector '.shop-card', text: "小岩カフェ"
  end
  test "administrator parent areas are searched lazily and saved as multiple parents" do
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    auth = ActionController::HttpAuthentication::Basic.encode_credentials(config[1], config[2])
    visit root_path
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: { "Authorization" => auth })
    visit edit_admin_area_node_path(@umeda)
    assert_no_selector 'select[name="area_node[parent_ids][]"]'
    find('[data-area-parents-target="query"]').set("江戸川")
    find('[data-area-parents-target="choices"] button', text: "江戸川区", match: :first).click
    assert_selector '[data-area-parents-target="selected"] button', text: "江戸川区"
    click_button "保存する"
    assert_text "エリアを保存しました"
    assert_equal [@kita.id, @edogawa.id].sort, @umeda.reload.parents.ids.sort
  ensure
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: {})
  end

  test "a slow recent choices request does not block choosing the whole area" do
    visit root_path
    page.execute_script(<<~JS)
      localStorage.setItem('suelog-recent-areas-v1', JSON.stringify([#{@umeda.id}]));
      window.originalAreaFetch = window.fetch;
      window.fetch = function(input, options) {
        const url = new URL(input, location.origin);
        if (url.pathname === '/area_choices' && url.searchParams.has('ids')) {
          window.delayedAreaRecent = true;
          return new Promise(() => {});
        }
        return window.originalAreaFetch.call(window, input, options);
      };
    JS
    open_picker
    assert_selector '[data-area-picker-target="apply"]', text: "全エリアを選ぶ"
    assert page.evaluate_script('window.delayedAreaRecent === true')
    find('[data-area-picker-target="apply"]').click
    assert_no_selector 'dialog[open]'
  ensure
    page.execute_script('if (window.originalAreaFetch) window.fetch = window.originalAreaFetch;')
  end

end
