require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"

class SeoReviewedPublicationTest < ActionDispatch::IntegrationTest
  include SeoSnapshotTestHelpers

  setup do
    Shop.update_all(approved: false, on_hold: false)
    Rails.cache.clear
    now = Time.current
    Shop.insert_all!(Array.new(5) { |i| { name: "審査対象#{i}", approved: true, on_hold: false, address: "大阪府吹田市江坂町1-1",
      nearest_station: "江坂駅から100m", genre: "居酒屋", smoking_area: 1, smoking_type: 0, smoking_unverified: false, created_at: now, updated_at: now } })
  end

  test "small pages require explicit demand intent approval and current quality while standard URLs remain unchanged" do
    path = "/areas/suita"
    get path
    assert_select "meta[name='robots'][content='noindex,follow']"
    defaults = GeographicPageMetadata.generated(**GeographicPageMetadata.definition(path), count: 5)
    review = { "minimum_shops" => "5", "approved" => "1", "demand_evidence" => "管理者が具体的な地域検索需要を確認した", "intent_evidence" => "対象地域の喫煙環境を比較できる登録情報がある" }
    result = SeoPageMetadataEditor.new(path: path, attributes: { publication_review: review }, expected_version: "new", defaults: defaults, change_note: "根拠を確認し審査").call
    assert result.changed
    assert_equal review, result.setting.revisions.last.after_values["publication_review"]
    with_precomputed_seo_snapshot do
      get path
      assert_select "meta[name='robots'][content='index,follow']"
      assert_select "link[rel='canonical'][href='https://suelog.jp#{path}']"
      get "/sitemaps/pages.xml"
      assert_includes response.body, "https://suelog.jp#{path}"
      assert_equal "index", SeoPageCatalog.new.rows.find { |row| row[:path] == path }[:status]
    end
    Shop.where(approved: true).limit(2).update_all(smoking_unverified: true)
    Rails.cache.clear
    with_precomputed_seo_snapshot do
      get path
      assert_select "meta[name='robots'][content='noindex,follow']"
      assert_equal "review_quality", SeoPageCatalog.new.rows.find { |row| row[:path] == path }[:reason]
      get "/sitemaps/pages.xml"
      assert_not_includes response.body, "https://suelog.jp#{path}"
    end
  end

  test "a threshold alone or missing approval cannot publish a page" do
    setting = SeoPageSetting.new(path: "/areas/suita", publication_review: { "minimum_shops" => "3" })
    assert_not setting.valid?
    assert setting.errors[:publication_review].any?
    assert_not SeoPageSetting.new(path: "/areas/suita", publication_review: "invalid").valid?
    assert_not SeoIndexPolicy.new.eligible?("/areas/suita", count: 5, ids: Shop.where(approved: true).pluck(:id))
    assert SeoIndexPolicy.new.eligible?("/areas/suita", count: 10)
  end
end
