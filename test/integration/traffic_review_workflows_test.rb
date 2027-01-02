require "test_helper"

class TrafficReviewWorkflowsTest < ActionDispatch::IntegrationTest
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    ShopReportsController::REPORT_LIMIT_STORE.clear
    Shop.update_all(approved: false)
    @shop = Shop.create!(name: "確認用店舗", genre: "カフェ", address: "大阪府吹田市", last_confirmed_on: Date.current,
      approved: true, smoking_unverified: true, smoking_area: :all_smoking, smoking_type: :both_ok)
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name:\s*"([^"]+)",\s*password:\s*"([^"]+)"/)
    @admin = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
  end

  test "experience reports stay pending and resolving them does not change approval or confirmation" do
    payload = { reason: ShopReport::OBSERVATIONS.first, visited_on: Date.current.iso8601, detail: "昼のカウンター席", status: "resolved" }
    assert_difference "ShopReport.count", 1 do
      post shop_shop_reports_path(@shop), params: { shop_report: payload }
      assert_response :redirect
    end
    report = ShopReport.order(:id).last
    assert report.pending?
    assert_includes report.detail, "利用日：#{Date.current.iso8601}"
    assert @shop.reload.smoking_unverified?
    assert_no_difference "ShopReport.count" do
      post shop_shop_reports_path(@shop), params: { shop_report: payload }
      assert_response :redirect
    end
    patch resolve_admin_shop_report_path(report), headers: @admin
    assert_response :redirect
    assert report.reload.resolved?
    assert @shop.reload.approved?
    assert_not @shop.on_hold?
    assert @shop.smoking_unverified?
  end

  test "invalid dates honeypots and repeated submissions are rejected without shop changes" do
    assert_no_difference "ShopReport.count" do
      post shop_shop_reports_path(@shop), params: { shop_report: { reason: ShopReport::OBSERVATIONS.first, visited_on: Date.tomorrow.iso8601 } }
      assert_response :unprocessable_entity
      post shop_shop_reports_path(@shop), params: { shop_report: { reason: "閉店した", website: "spam" } }
      assert_response :unprocessable_entity
    end
    11.times { |i| post shop_shop_reports_path(@shop), params: { shop_report: { reason: "その他", detail: "報告#{i}" } } }
    assert_response :too_many_requests
    assert @shop.reload.approved?
  end

  test "article review checks only cited shops and never edits the article or invents closure" do
    article = Article.create!(title: "記事の確認", slug: "audit-traffic", body: "[shop id=#{@shop.id}]", published: true, published_at: 1.day.ago)
    @shop.update_columns(updated_at: article.rich_text_body.updated_at + 1.minute)
    before = article.attributes.slice("updated_at", "published_at")
    get information_review_admin_article_path(article)
    assert_response :unauthorized
    get information_review_admin_article_path(article), headers: @admin
    assert_response :success
    assert_select "li", text: /本文の最終編集後に店舗情報を更新/
    assert_select "li", text: /喫煙情報が利用者未確認/
    assert_equal before, article.reload.attributes.slice("updated_at", "published_at")
  end

  test "freshness list is bounded and offers existing GSC worklists without running aggregates" do
    get freshness_admin_shops_path
    assert_response :unauthorized
    queries = []
    callback = ->(*args) { queries << args.last[:sql] unless args.last[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get freshness_admin_shops_path, headers: @admin }
    assert_response :success
    assert_select "li", text: /確認用店舗/
    assert_select 'a[href*="kind=shop"]'
    # The existing admin navigation has its own cached badge counts. The new
    # freshness read itself must be one bounded shop query, not an aggregate.
    reads = queries.select { |sql| sql.include?("last_confirmed_on") && sql.include?("shops") }
    assert_equal 1, reads.size
    assert reads.none? { |sql| sql.match?(/COUNT\(|GROUP BY/i) }
    assert_match(/LIMIT/i, reads.first)
  end
end
