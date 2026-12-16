require "application_system_test_case"

class ShopEditHoursCopyTest < ApplicationSystemTestCase
  test "public and admin editors paste day hours to only the selected day" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "営業時間コピー確認", address: "大阪府大阪市北区梅田1-1", genre: "カフェ", last_confirmed_on: Date.current, approved: true, smoking_area: :all_smoking, smoking_type: :both_ok,
      opening_hours_text: "月 11:00-14:00、17:00-22:00\n火 10:00-20:00\n水 12:00-21:00")
    visit new_shop_shop_edit_request_path(shop)
    verify_copy

    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) })
    visit edit_admin_shop_path(shop)
    verify_copy
  ensure
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: {})
  end

  private

  def verify_copy
    assert_selector "[data-hours-row='mon'] [data-paste-hours][disabled]"
    ready = false
    Timeout.timeout(5) do
      until ready
        ready = page.evaluate_script("!!window.Stimulus?.getControllerForElementAndIdentifier(document.querySelector('[data-controller=hours-builder]'), 'hours-builder')")
        sleep 0.05 unless ready
      end
    end
    original_wednesday = page.evaluate_script("Array.from(document.querySelector('[data-hours-row=wed]').querySelectorAll('input,select')).map(e => e.type === 'checkbox' ? e.checked : e.value)")
    within "[data-hours-row='mon']" do
      find("[data-hours-open]").check
      find("[data-hours-start1]").select("11:00")
      find("[data-hours-end1]").select("14:00")
      find("[data-hours-start2]").select("17:00")
      find("[data-hours-end2]").select("22:00")
      click_button "コピー"
    end
    within "[data-hours-row='tue']" do
      click_button "ペースト"
      assert_equal "11:00", find("[data-hours-start1]").value
      assert_equal "14:00", find("[data-hours-end1]").value
      assert_equal "17:00", find("[data-hours-start2]").value
      assert_equal "22:00", find("[data-hours-end2]").value
    end
    assert_equal original_wednesday, page.evaluate_script("Array.from(document.querySelector('[data-hours-row=wed]').querySelectorAll('input,select')).map(e => e.type === 'checkbox' ? e.checked : e.value)")
    assert_selector "[data-hours-copy-status]", text: "ペーストしました"
  end
end
