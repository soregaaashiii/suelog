require "application_system_test_case"

class HolidayRegularHoursTest < ApplicationSystemTestCase
  test "registration and editing expose three independent regular-day choices and persist them" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    visit new_shop_path
    find("summary", text: "詳細情報を追加する（任意）").click
    assert_selector "[data-hours-regular]", count: 3
    within "[data-hours-row='holiday']" do
      find("[data-hours-regular]").check
      assert_selector "[data-hours-start1][disabled]"
    end
    assert_match "祝日 通常の曜日と同じ", find("#shop_opening_hours_text", visible: false).value
    assert_no_selector "[data-hours-row='pre_holiday'] [data-hours-start1][disabled]"

    shop = Shop.create!(name: "祝日設定の保存", address: "大阪府大阪市北区梅田1-1", genre: "カフェ", last_confirmed_on: Date.current, approved: true, smoking_area: :all_smoking, smoking_type: :both_ok,
      opening_hours_text: "月 11:00-14:00", holiday_hours_text: "祝日 09:00-10:00")
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) })
    visit edit_admin_shop_path(shop)
    assert_selector "[data-hours-regular]", count: 3
    %w[holiday pre_holiday post_holiday].each do |day|
      within "[data-hours-row='#{day}']" do
        find("[data-hours-regular]").check
        assert_selector "[data-hours-start1][disabled]"
      end
    end
    find("input[name=commit_action][value=update]").click
    assert_no_selector "[data-hours-row]"
    shop.reload
    assert_equal %w[祝日 祝前 祝後], OpeningHoursParser.regular_day_labels(shop.opening_hours_text)
    assert_nil shop.holiday_hours_text
    visit edit_admin_shop_path(shop)
    assert_selector "[data-hours-regular]:checked", count: 3
    visit new_shop_shop_edit_request_path(shop)
    assert_selector "[data-hours-regular]:checked", count: 3
  ensure
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: {})
  end
end
