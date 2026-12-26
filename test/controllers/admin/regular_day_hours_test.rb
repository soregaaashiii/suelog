require "test_helper"

class Admin::RegularDayHoursTest < ActionDispatch::IntegrationTest
  setup do
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    @shop = Shop.create!(name: "祝日変更", address: "大阪市北区梅田1-1", genre: "カフェ", last_confirmed_on: Date.current, smoking_area: :all_smoking, smoking_type: :both_ok,
      opening_hours_text: "月 11:00-14:00", holiday_hours_text: "祝日 09:00-10:00")
  end

  test "admin registration has three regular-day choices" do
    get new_admin_shop_path, headers: @headers
    assert_response :success
    assert_select "[data-hours-regular]", count: 3
    assert_select "[data-hours-row='mon'] [data-hours-regular]", count: 0
  end

  test "approved edit request preserves regular-day settings and clears old holiday override" do
    request = @shop.shop_edit_requests.create!(proposed_smoking_area: "area_all_smoking", proposed_smoking_type: "type_both_ok",
      proposed_opening_hours_text: "月 11:00-14:00\n祝日 通常の曜日と同じ\n祝前 通常の曜日と同じ\n祝後 通常の曜日と同じ",
      proposed_holiday_hours_text: @shop.holiday_hours_text)
    patch approve_admin_shop_edit_request_path(request), headers: @headers
    assert_response :redirect
    assert request.reload.approved?
    assert_equal %w[祝日 祝前 祝後], OpeningHoursParser.regular_day_labels(@shop.reload.opening_hours_text)
    assert_nil @shop.holiday_hours_text
    get shop_path(@shop)
    assert_response :success
    assert_includes response.body, "祝日 通常の曜日と同じ"
  end
end
