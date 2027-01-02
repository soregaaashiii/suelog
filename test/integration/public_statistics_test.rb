require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"
require_relative "../support/search_console_test_helpers"

class PublicStatisticsTest < ActionDispatch::IntegrationTest
  include SeoSnapshotTestHelpers
  include SearchConsoleTestHelpers
  setup { seed_gsc_catalog }

  test "statistics reuse complete snapshot counts without shop aggregates or all definition expansion" do
    with_precomputed_seo_snapshot do
      queries = []
      callback = ->(*args) { queries << args.last[:sql] unless args.last[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        rows = PublicAreaStatistics.new.rows(kind: "region")
        assert rows.any?
        assert_equal rows.sort_by { |row| [-row[:count], row[:path]] }, rows
        assert_operator rows.size, :<=, 20
      end
      assert_empty queries
      get statistics_path, headers: { "User-Agent" => "SuelogTestBot" }
      assert_response :success
      assert_select "h1", text: /掲載店舗データ/
      assert_select 'link[rel="canonical"][href="http://www.example.com/statistics"]'
      assert_select 'meta[name="robots"][content="index,follow"]'
      assert_select "li", text: /合計は全国の店舗数になりません/
      assert_includes PublicSitemap.new.pages, "https://suelog.jp/statistics"
    end
  end

  test "filtered statistics are noindex and never invent unsupported metrics" do
    get statistics_path(metric: "paper"), headers: { "User-Agent" => "SuelogTestBot" }
    assert_response :success
    assert_select 'meta[name="robots"][content="noindex,follow"]'
    assert_select 'link[rel="canonical"][href="http://www.example.com/statistics"]'
    assert_select "p", text: /紙タバコ対応の登録店舗/
    get statistics_path(metric: "invented")
    assert_response :not_found
  end
  test "empty statistics are consistently noindex and absent from sitemap and GSC inventory" do
    Shop.update_all(approved: false)
    Rails.cache.clear
    get statistics_path, headers: { "User-Agent" => "SuelogTestBot" }
    assert_response :success
    assert_select 'meta[name="robots"][content="noindex,follow"]'
    assert_not_includes PublicSitemap.new.pages, "https://suelog.jp/statistics"
    row = SearchConsolePageCatalog.new.send(:extra_rows, ["/statistics"]).sole
    assert_equal "noindex", row.fetch(:status)
    assert_equal "no_published_statistics", row.fetch(:reason)
  end

end
