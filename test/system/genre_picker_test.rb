require "application_system_test_case"
require_relative "../support/genre_catalog_fixture"
require_relative "../support/area_catalog_fixture"
class GenrePickerBrowserTest < ApplicationSystemTestCase
  include GenreCatalogFixture
  include AreaCatalogFixture
  setup do
    page.driver.browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: true)
    setup_area_catalog
    setup_genre_catalog
    @shop = genre_shop("焼き鳥の店", genre: "焼鳥")
    @cafe = genre_shop("カフェの店", genre: "カフェ")
    @curry = genre_shop("カレーの店", genre: "その他", genre_other: "インドカレー")
    assert_equal [@cafe.id], genre_named("カフェ").shop_scope.pluck(:id)
    assert_includes @kita.shop_scope.pluck(:id), @cafe.id
    assert_includes @umeda.shop_scope.pluck(:id), @cafe.id
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
  end
  teardown { Genres::Indexer.clear_cache!; Areas::Indexer.clear_cache!; page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") }
  def open_genres
    find('[data-genre-picker-target="trigger"]').click
    assert_selector '[data-genre-picker-target="dialog"][open]'
  end
  def genre_choice(text)
    find('[data-genre-picker-target="dialog"] .area-picker__choice', text: text, match: :first).click
  end
  def direct(text)
    find('[data-genre-picker-target="query"]').set(text)
    genre_choice(text == "やきとり" ? "焼き鳥" : text)
    assert_no_selector '[data-genre-picker-target="dialog"][open]'
  end
  def submit_genre
    id = find('.genre-picker input[name="genre_id"]', visible: :all).value
    find('form.search-form [type="submit"]').click
    Selenium::WebDriver::Wait.new(timeout: 8).until { URI.decode_www_form(URI.parse(page.current_url).query.to_s).to_h['genre_id'].to_s == id }
  end
  test "one click on another search field switches directly out of the picker" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 1280, height: 1100, deviceScaleFactor: 1, mobile: false)
    visit root_path(q: "残す文字", smoking_type: "both_ok")
    find('[data-area-picker-target="trigger"]').click
    assert_selector '[data-area-picker-target="dialog"][open]'
    # Keep the controls visible behind the backdrop, as on a wide screen.
    page.execute_script("document.querySelector('dialog[open]').style.cssText = 'position:fixed;inset:0 auto auto 0;margin:0;width:240px;height:200px;max-height:200px' ")
    click_search_coordinate('[data-genre-picker-target="trigger"]')
    assert_no_selector '[data-area-picker-target="dialog"][open]'
    assert_selector '[data-genre-picker-target="dialog"][open]'
    page.execute_script("document.querySelector('dialog[open]').style.cssText = 'position:fixed;inset:0 auto auto 0;margin:0;width:240px;height:200px;max-height:200px' ")
    click_search_coordinate('input[name="q"]')
    assert_no_selector 'dialog[open]'
    assert_equal "q", page.evaluate_script("document.activeElement.name")
    assert_field "q", with: "残す文字"
    assert_equal "both_ok", find('select[name="smoking_type"]').value
  end

  def click_search_coordinate(selector)
    point = page.evaluate_script("(() => { const r = document.querySelector(#{selector.to_json}).getBoundingClientRect(); return { x: r.x + r.width/2, y: r.y + r.height/2 } })()")
    page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type: "mousePressed", x: point["x"], y: point["y"], button: "left", clickCount: 1)
    page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type: "mouseReleased", x: point["x"], y: point["y"], button: "left", clickCount: 1)
  end

  test "reopening uses cached choices even when the network becomes unavailable" do
    visit root_path
    open_genres
    assert_selector '[data-genre-picker-target="choices"] .area-picker__choice'
    find('[data-action="genre-picker#close"]').click
    page.execute_script("window.fetch = () => Promise.reject(new Error('offline'))")
    open_genres
    assert_selector '[data-genre-picker-target="choices"] .area-picker__choice'
    assert_no_text "読み込めませんでした"
  end
  test "mobile direct aliases preserve conditions and selected URL survives reload and back" do
    visit root_path(area_id: @kita.id, smoking_area: "all_smoking", smoking_type: "both_ok", q: "店", sort: "newest")
    initial = page.current_url
    open_genres
    direct("やきとり")
    assert_equal initial, page.current_url
    assert_field 'q', with: '店'
    assert_select 'smoking_type', selected: '紙・加熱式OK'
    assert_equal @kita.id.to_s, find('.area-picker input[name="area_id"]', visible: :all).value
    submit_genre
    assert_selector '.shop-card', count: 1, text: '焼き鳥の店'
    page.refresh
    assert_selector '[data-genre-picker-target="trigger"]', text: '焼き鳥'
    open_genres
    direct('カフェ')
    submit_genre
    assert_selector '.shop-card', count: 1, text: 'カフェの店'
    page.go_back
    assert_selector '[data-genre-picker-target="trigger"]', text: '焼き鳥'
    assert_selector '.shop-card', count: 1, text: '焼き鳥の店'
  end
  test "categories and optional third levels select whole category or leaf with no extra confirmation" do
    visit root_path
    open_genres
    genre_choice('肉料理')
    assert_selector '[data-genre-picker-target="apply"]', text: '肉料理全体を選ぶ'
    find('[data-genre-picker-target="apply"]').click
    assert_no_selector 'dialog[open]'
    assert_equal category('meat').id.to_s, find('.genre-picker input[name="genre_id"]', visible: :all).value
    find('[data-genre-clear]').click
    assert_selector '[data-genre-picker-target="trigger"]', text: 'ジャンルを選ぶ'
    open_genres
    genre_choice('定食・軽食')
    genre_choice('カレー')
    assert_selector '[data-genre-picker-target="apply"]', text: 'カレー全体を選ぶ'
    genre_choice('インドカレー')
    assert_no_selector 'dialog[open]'
    assert_equal genre_named('インドカレー').id.to_s, find('.genre-picker input[name="genre_id"]', visible: :all).value
  end
  test "popular and recent are direct and mobile dialog fits viewport without keyboard autofocus" do
    visit root_path
    open_genres
    assert_not_equal 'genre-picker-query-main', page.evaluate_script('document.activeElement.id')
    find('[data-genre-picker-target="popular"] button', text: 'カフェ').click
    visit root_path
    open_genres
    assert_selector '[data-genre-picker-target="recent"] button', text: 'カフェ'
    bounds = page.evaluate_script("(() => {const r=document.querySelector('dialog[open]').getBoundingClientRect();return [r.left,r.right,r.bottom,innerWidth,innerHeight]})()")
    assert_operator bounds[0], :>=, 0
    assert_operator bounds[1], :<=, bounds[3]
    assert_operator bounds[2], :<=, bounds[4]
    assert_operator first('[data-genre-picker-target="dialog"] .area-picker__choice').rect.height, :>=, 44
    FileUtils.mkdir_p(Rails.root.join('outputs/genre-search'))
    page.save_screenshot(Rails.root.join('outputs/genre-search/mobile.png'))
    find('[data-genre-picker-target="recent"] button', text: 'カフェ').click
    assert_no_selector 'dialog[open]'
  end
  test "desktop cancellation and changing genre from SEO route retain area" do
    genre_shop("梅田居酒屋", genre: "居酒屋")
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    visit umeda_genre_path('izakaya')
    open_genres
    assert_equal 'genre-picker-query-main', page.evaluate_script('document.activeElement.id')
    page.send_keys(:escape)
    assert_no_selector 'dialog[open]'
    open_genres
    direct('カフェ')
    assert_equal @umeda.id.to_s, find('.area-picker input[name="area_id"]', visible: :all).value
    submit_genre
    assert_equal '/', URI.parse(page.current_url).path
    assert_selector '.shop-card', count: 1, text: 'カフェの店'
    open_genres
    page.save_screenshot(Rails.root.join('outputs/genre-search/desktop.png'))
  end
  test "map picker waits for search and preserves other inputs without navigation" do
    visit map_path(q: '店', station: '梅田', smoking_type: 'both_ok')
    page.execute_script("window.genreChanges=0;document.getElementById('map-genre').addEventListener('change',()=>window.genreChanges++)")
    before = URI.decode_www_form(URI.parse(page.current_url).query.to_s).to_h
    origin = page.evaluate_script("performance.timeOrigin")
    open_genres
    direct('焼き鳥')
    assert_equal genre_named('焼き鳥').id.to_s, find('#map-genre-id', visible: :all).value
    assert_equal 0, page.evaluate_script('window.genreChanges')
    assert_equal before, URI.decode_www_form(URI.parse(page.current_url).query.to_s).to_h
    assert_equal origin, page.evaluate_script("performance.timeOrigin")
    assert_field "map-keyword", with: "店"
    assert_equal "梅田", find("#map-station", visible: :all).value
    find('[data-genre-clear]').click
    assert_equal '', find('#map-genre-id', visible: :all).value
    assert_selector '[data-genre-picker-target="trigger"]', text: 'ジャンルを選ぶ'
  end

end
