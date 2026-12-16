require "test_helper"

class Admin::NavigationHelperTest < ActionView::TestCase
  include Admin::NavigationHelper

  test "pending navigation counts keep their values with one database query" do
    ContactMessage.create!(name: "確認", email: "nav@example.test", subject: "未対応", body: "確認")
    ContactMessage.create!(name: "確認", email: "nav@example.test", subject: "対応済み", body: "確認", resolved_at: Time.current)
    expected = {
      reviews: Review.where(status: 0).count,
      shops: Shop.where(approved: false).where(rejected: [false, nil]).count,
      edit_requests: ShopEditRequest.where(status: 0).count,
      reports: ShopReport.where(status: 0).count + ReviewReport.where(status: 0).count,
      contacts: ContactMessage.pending.count
    }
    sql = []
    subscriber = lambda do |_name, _started, _finished, _id, payload|
      sql << payload[:sql].to_s unless payload[:name] == "SCHEMA" || payload[:cached]
    end

    values = ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
      {
        reviews: pending_reviews_count,
        shops: pending_shops_count,
        edit_requests: pending_edit_requests_count,
        reports: pending_reports_count,
        contacts: contact_messages_count
      }
    end

    assert_equal expected, values
    assert_equal 1, sql.count { |statement| statement.include?("COUNT(*)") }
  end
end
