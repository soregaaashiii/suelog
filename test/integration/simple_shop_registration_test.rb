require "test_helper"

class SimpleShopRegistrationTest < ActionDispatch::IntegrationTest
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
  end

  def basics
    { name: "かんたん登録カフェ", nearest_station: "梅田駅", genre: "カフェ" }
  end

  test "only three basic fields are required and optional fields are collapsed" do
    get new_shop_path
    assert_response :success
    assert_select "#shop-form [required]", count: 3
    %w[name nearest_station genre].each { |field| assert_select "#shop_#{field}[required]" }
    assert_select "details.shop-registration-details:not([open])" do
      assert_select "#shop_address:not([required])"
      assert_select "#shop_last_confirmed_on:not([required])"
      assert_select "#shop_smoking_area:not([required])"
      assert_select "input[type='file']", count: 4
    end
    assert_select "details input[type='submit']", count: 0
  end

  test "three fields save a pending shop without invented location date or smoking facts" do
    assert_difference "Shop.count", 1 do
      post shops_path, params: { shop: basics.merge(approved: true) }
    end
    shop = Shop.order(:id).last
    assert_redirected_to shop_path(shop)
    assert_not shop.approved?
    assert_nil shop.address
    assert_nil shop.last_confirmed_on
    assert_nil shop.latitude
    assert_nil shop.longitude
    assert_equal "unknown", shop.smoking_area
    assert_equal "unknown", shop.smoking_type
    assert_equal "梅田駅", shop.nearest_station
    refute Shop.public_listing.exists?(shop.id)
    follow_redirect!
    assert_response :success
    assert_includes response.body, "承認待ち"
  end

  test "each of the three fields is required on the server" do
    basics.keys.each do |key|
      assert_no_difference "Shop.count" do
        post shops_path, params: { shop: basics.merge(key => " ") }
      end
      assert_response :unprocessable_entity
    end
  end

  test "optional details persist and invalid optional details remain visible for correction" do
    assert_difference "Shop.count", 1 do
      post shops_path, params: { shop: basics.merge(address: "大阪府大阪市北区梅田1-1", phone: "0612340001",
        last_confirmed_on: Date.current, smoking_area: "all_smoking", smoking_type: "both_ok", public_store_details: "カウンター席で喫煙可") }
    end
    shop = Shop.order(:id).last
    assert_equal "大阪府大阪市北区梅田1-1", shop.address
    assert_equal "カウンター席で喫煙可", shop.public_store_details
    assert_equal Date.current, shop.last_confirmed_on
    assert_no_difference "Shop.count" do
      post shops_path, params: { shop: basics.merge(last_confirmed_on: Date.tomorrow) }
    end
    assert_response :unprocessable_entity
    assert_select "details.shop-registration-details[open]"
    assert_select "#shop_name[value='かんたん登録カフェ']"
    assert_select "#shop_nearest_station[value='梅田駅']"
  end

  test "simple registration does not relax normal validation or approval requirements" do
    shop = Shop.new(basics)
    assert_not shop.valid?
    assert_includes shop.errors.attribute_names, :address
    assert_includes shop.errors.attribute_names, :last_confirmed_on
    shop.approved = true
    assert_not shop.valid?(:public_registration)
    assert_includes shop.errors.attribute_names, :address
    assert_includes shop.errors.attribute_names, :last_confirmed_on
  end
end
