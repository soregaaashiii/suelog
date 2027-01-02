require "test_helper"
require_relative "../support/search_console_test_helpers"
require_relative "../support/seo_snapshot_test_helpers"

class SeoDistinctIntentReviewTest < ActionDispatch::IntegrationTest
  include SearchConsoleTestHelpers
  include SeoSnapshotTestHelpers

  setup do
    seed_gsc_catalog
    Shop.where(approved: true).update_all(genre: "居酒屋")
    Rails.cache.clear
    @path = "/areas/suita/genre/izakaya"
    @review = { "minimum_shops" => "10", "approved" => "1", "retain_intent" => "1",
      "demand_evidence" => "管理者が地域と居酒屋を指定する検索需要を個別確認した",
      "intent_evidence" => "一般店舗一覧とは別に居酒屋の営業時間と喫煙条件を比較する意図がある" }
  end

  test "distinct intent is opt in and keeps default canonical decisions until explicitly reviewed" do
    baseline = SeoPageCatalog.new.rows
    row = baseline.find { |item| item[:path] == @path }
    assert_equal "noindex", row[:status]
    assert_equal "near_parent", row[:reason]
    baseline_index = baseline.count { |item| item[:status] == "index" }
    setting = SeoPageSetting.create!(path: @path, publication_review: @review)
    with_precomputed_seo_snapshot do
      get @path
      assert_select "meta[name='robots'][content='index,follow']"
      assert_select "link[rel='canonical'][href='https://suelog.jp#{@path}']"
      rows = SeoPageCatalog.new.rows
      assert_equal baseline.size, rows.size
      assert_equal baseline_index + 1, rows.count { |item| item[:status] == "index" }
      get "/sitemaps/geographic-facets.xml"
      assert_includes response.body, "https://suelog.jp#{@path}"
      assert_equal false, SeoIndexPolicy.new.retain_intent?(@path, "/stations/esaka/genre/izakaya", ids: Shop.approved.pluck(:id))
    end
    Shop.approved.limit(6).update_all(smoking_unverified: true)
    Rails.cache.clear
    with_precomputed_seo_snapshot do
      get @path
      assert_select "meta[name='robots'][content='noindex,follow']"
      assert_equal "review_quality", SeoPageCatalog.new.rows.find { |item| item[:path] == @path }[:reason]
    end
    assert_equal @review, setting.reload.publication_review
  end

  test "missing demand intent or approval cannot bypass duplicate review" do
    %w[demand_evidence intent_evidence approved].each do |field|
      assert_not SeoPageSetting.new(path: @path, publication_review: @review.except(field)).valid?
    end
    assert_not SeoPageSetting.new(path: @path, publication_review: @review.except("retain_intent")).valid?
  end
end
