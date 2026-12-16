require "test_helper"

class Admin::ContactMessagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read
    credentials = config.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
    @pending = ContactMessage.create!(name: "問い合わせ確認", email: "contact@example.test", subject: "未対応の確認", body: "本文はそのまま保持")
    @resolved = ContactMessage.create!(name: "問い合わせ確認", email: "contact@example.test", subject: "対応済みの確認", body: "対応済みの本文", resolved_at: 1.day.ago)
  end

  test "list defaults to pending and supports resolved and all filters" do
    get admin_contact_messages_path, headers: @headers
    assert_response :success
    assert_select "tbody", text: /未対応の確認/
    assert_select "tbody", text: /対応済みの確認/, count: 0
    assert_select "a[aria-current=page]", text: /未対応/
    assert_select "form[action='#{resolve_admin_contact_message_path(@pending, status: 'pending')}']"
    assert_select ".admin-nav__link", text: /お問い合わせ/ do
      assert_select ".admin-badge", text: ContactMessage.pending.count.to_s
    end
    get admin_contact_messages_path(status: "resolved"), headers: @headers
    assert_select "tbody", text: /対応済みの確認/
    assert_select "tbody", text: /未対応の確認/, count: 0
    get admin_contact_messages_path(status: "all"), headers: @headers
    assert_select "tbody", text: /未対応の確認/
    assert_select "tbody", text: /対応済みの確認/
  end

  test "resolve is idempotent and reopen preserves contact content and selected filter" do
    original = @pending.attributes.slice("name", "email", "subject", "body")
    patch resolve_admin_contact_message_path(@pending, status: "all"), headers: @headers
    assert_response :see_other
    assert_redirected_to admin_contact_messages_path(status: "all")
    timestamp = @pending.reload.resolved_at
    assert timestamp.present?
    travel 1.hour do
      patch resolve_admin_contact_message_path(@pending), headers: @headers
      assert_equal timestamp, @pending.reload.resolved_at
    end
    get admin_contact_message_path(@pending, status: "resolved"), headers: @headers
    assert_response :success
    assert_select "form[action='#{reopen_admin_contact_message_path(@pending, status: 'resolved')}']"
    patch reopen_admin_contact_message_path(@pending, status: "resolved"), headers: @headers
    assert_redirected_to admin_contact_messages_path(status: "resolved")
    assert_nil @pending.reload.resolved_at
    assert_equal original, @pending.attributes.slice("name", "email", "subject", "body")
  end

  test "status actions require authentication and sanitize filter" do
    patch resolve_admin_contact_message_path(@pending)
    assert_response :unauthorized
    assert_nil @pending.reload.resolved_at
    patch reopen_admin_contact_message_path(@resolved)
    assert_response :unauthorized
    assert @resolved.reload.resolved?
    patch resolve_admin_contact_message_path(@pending, status: "https://example.test"), headers: @headers
    assert_redirected_to admin_contact_messages_path(status: "pending")
    assert_no_difference "ContactMessage.count" do
      get admin_contact_messages_path(status: "all"), headers: @headers
    end
  end
end
