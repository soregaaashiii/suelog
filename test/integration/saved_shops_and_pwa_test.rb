require "test_helper"

class SavedShopsAndPwaTest < ActionDispatch::IntegrationTest
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    @shop = Shop.create!(name: "保存店舗", genre: "カフェ", address: "大阪府吹田市", last_confirmed_on: Date.current,
      approved: true, smoking_area: :all_smoking, smoking_type: :both_ok)
  end

  test "saved identifiers resolve to current public facts and never expose held or pending shops" do
    pending = @shop.dup
    pending.name = "未公開店舗"
    pending.approved = false
    pending.save!
    get saved_shops_path
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select 'meta[name="robots"][content="noindex,follow"]'
    post saved_shop_records_path, params: { ids: [@shop.id, pending.id] }, as: :json
    assert_response :success
    assert_includes response.body, "保存店舗"
    assert_not_includes response.body, "未公開店舗"
    @shop.update_columns(on_hold: true)
    post saved_shop_records_path, params: { ids: [@shop.id] }, as: :json
    assert_response :success
    assert_not_includes response.body, "保存店舗"
    post saved_shop_records_path, params: { ids: ["1 OR 1=1"] }, as: :json
    assert_response :bad_request
    post saved_shop_records_path, params: { ids: Array.new(51, @shop.id) }, as: :json
    assert_response :bad_request
  end

  test "PWA uses matching branding and a single generic offline asset" do
    get "/manifest.json"
    assert_response :success
    manifest = JSON.parse(response.body)
    assert_equal "吸えログ", manifest.fetch("name")
    assert_equal "#0b0b0b", manifest.fetch("background_color")
    get "/service-worker.js"
    assert_response :success
    assert_includes response.media_type, "javascript"
    assert_equal "/", response.headers["Service-Worker-Allowed"]
    assert_equal "noindex", response.headers["X-Robots-Tag"]
    assert_includes response.body, "Never cache a page"
  end
end
