require "application_system_test_case"

class ShopCardNavigationTest < ApplicationSystemTestCase
  setup do
    @original_variant_processor = ActiveStorage.variant_processor
    @original_variant_transformer = ActiveStorage.variant_transformer
    begin
      require "vips" if @original_variant_processor == :vips
    rescue LoadError
      # Use the already available ImageMagick backend on hosts without libvips.
      ActiveStorage.variant_processor = :mini_magick
      ActiveStorage.variant_transformer = ActiveStorage::Transformers::ImageMagick
    end
    Shop.update_all(approved: false, on_hold: false)
    @shop = Shop.create!(name: "カード全面タップ確認", genre: "居酒屋", address: "大阪府大阪市北区梅田1-1",
      nearest_station: "大阪駅から100m", approved: true, on_hold: false, smoking_area: :all_smoking,
      smoking_type: :both_ok, smoking_unverified: false, last_confirmed_on: Date.current)
    Rails.cache.clear
  end

  teardown do
    ActiveStorage.variant_processor = @original_variant_processor
    ActiveStorage.variant_transformer = @original_variant_transformer
  end

  test "station text and card padding open the shop on desktop and mobile" do
    [ 1280, 390 ].each do |width|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 900, deviceScaleFactor: 1, mobile: width < 640)
      visit "/"
      assert_selector ".shop-card", count: 1
      # Real pointer actions hit the card-wide native link over the address text.
      address = find(".shop-card__address")
      page.execute_script("arguments[0].scrollIntoView({block: 'center', behavior: 'instant'})", address)
      page.driver.browser.action.move_to(address.native).click.perform
      assert_current_path shop_path(@shop)
      visit "/"
      card = find(".shop-card")
      page.execute_script("arguments[0].scrollIntoView({block: 'center', behavior: 'instant'})", card)
      point = page.evaluate_script("(() => { const r=document.querySelector('.shop-card').getBoundingClientRect(); return {x:r.left+12,y:r.bottom-12}; })()")
      page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type: "mousePressed", x: point["x"], y: point["y"], button: "left", clickCount: 1)
      page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type: "mouseReleased", x: point["x"], y: point["y"], button: "left", clickCount: 1)
      assert_current_path shop_path(@shop)
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "area links keep their own destination" do
    visit "/"
    within(".shop-card") { click_link "梅田の一覧へ" }
    assert_current_path umeda_path
  end

  test "photo controls remain above the full card link" do
    image = Rails.root.join("app/assets/images/fallbacks").glob("*.{png,jpg,jpeg,webp}").first
    raise "fallback fixture unavailable" unless image
    2.times { |i| @shop.food_photos.attach(io: File.open(image), filename: "card-photo-#{i}#{image.extname}") }
    visit "/"
    assert_selector ".shop-card__dot", count: 2
    within(".shop-card") { find("button[aria-label='次の画像']").click }
    assert_current_path "/"
    assert_selector ".shop-card__dot", count: 2
    within(".shop-card") { click_link "喫煙状況・地図・予約を見る" }
    assert_current_path shop_path(@shop)
  end
end
