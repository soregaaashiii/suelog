require "application_system_test_case"

class ContactBulkResolveTest < ApplicationSystemTestCase
  test "checkbox selection and select all submit only pending contacts without nested forms" do
    first = ContactMessage.create!(name: "確認", email: "bulk@example.test", subject: "一括確認A", body: "内容A")
    second = ContactMessage.create!(name: "確認", email: "bulk@example.test", subject: "一括確認B", body: "内容B")
    done = ContactMessage.create!(name: "確認", email: "bulk@example.test", subject: "対応済み確認", body: "内容", resolved_at: 1.day.ago)
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) })
    visit admin_contact_messages_path(status: "all")
    assert_button "まとめて対応済みにする", disabled: true
    find("input[name='contact_message_ids[]'][value='#{first.id}']").check
    assert_selector "[data-contact-selection-target=count]", text: "1件選択中"
    click_button "まとめて対応済みにする"
    assert_text "1件を対応済みにしました"
    assert first.reload.resolved?
    assert_not second.reload.resolved?
    assert done.reload.resolved?
    find("[data-contact-selection-target=all]").check
    assert_selector "[data-contact-selection-target=count]", text: /[1-9]\d*件選択中/
    click_button "まとめて対応済みにする"
    assert_no_selector "input[name='contact_message_ids[]']"
    assert second.reload.resolved?
  ensure
    page.driver.browser.execute_cdp("Network.setExtraHTTPHeaders", headers: {})
  end
end
