require "csv"
require "test_helper"
require_relative "../support/search_console_test_helpers"

class SearchConsoleCoverageTest < ActiveSupport::TestCase
  include SearchConsoleTestHelpers
  setup { seed_gsc_catalog }
  teardown { close_gsc_files }

  test "page imports resolve public records and old URLs but exclude drafts and private shops" do
    shop = Shop.approved.first
    private_shop = Shop.where(approved: false).first || Shop.create!(name: "非公開", genre: "カフェ", address: "大阪", approved: false)
    article = Article.create!(title: "実績対象", slug: "gsc-record-public", published: true, published_at: 1.day.ago)
    draft = Article.create!(title: "予約記事", slug: "gsc-record-draft", published: true, published_at: 1.day.from_now)
    paths = [ "/shops/#{shop.id}", "/shops/#{private_shop.id}", "/articles/#{article.slug}", "/articles/#{draft.slug}", "/umeda/genre/izakaya", "/" ]
    report = SearchConsoleCsvImporter.new(current_file: gsc_upload(gsc_csv(*paths.map { |p| [ "https://suelog.jp#{p}", 1, 100, "1%", 8 ] })), attributes: gsc_attributes).call
    expected = paths.values_at(0, 2, 4, 5)
    assert_equal expected.sort, report.page_metrics.pluck(:path).sort
    rows = SearchConsolePageCatalog.new(report: report).rows
    assert_equal expected.sort, rows.select { |row| %w[shop article legacy main].include?(row[:kind]) }.map { |row| row[:path] }.sort
    assert_equal 1, rows.find { |row| row[:path] == "/shops/#{shop.id}" }[:count]
    assert SearchConsolePageCatalog.new.rows.none? { |row| row[:kind] == "shop" }
  end

  test "query exports without page dimension do not infer page competition" do
    pages = gsc_upload(gsc_csv([ "https://suelog.jp/areas/suita", 5, 1000, "0.5%", 12 ]))
    queries = CSV.generate do |csv|
      csv << [ "上位のクエリ", "クリック数", "表示回数", "CTR", "掲載順位" ]
      csv << [ "江坂 居酒屋 紙タバコ", 5, 1000, "0.5%", 12 ]
    end
    report = SearchConsoleCsvImporter.new(current_file: pages, current_queries_file: gsc_upload(queries), attributes: gsc_attributes).call
    assert_nil report.query_metrics.sole.path
    row = SearchConsoleQueryOpportunities.new(report).call.sole
    assert_equal "/stations/esaka/genre/izakaya/smoking/paper", row[:candidate_path]
    assert_equal "noindex", row[:candidate_state]
    assert_not row[:page_comparison]
    assert_not row[:candidate_unobserved], "query-only exports cannot identify a landing mismatch"
    assert_equal 0.5, row[:ctr]
  end

  test "page query exports retain competing observed URLs and comparable period metrics" do
    current = gsc_upload(gsc_csv([ "https://suelog.jp/areas/suita", 3, 300, "1%", 9 ]))
    previous = gsc_upload(gsc_csv([ "https://suelog.jp/areas/suita", 2, 200, "1%", 10 ]))
    queries = CSV.generate do |csv|
      csv << [ "Query", "Page", "Clicks", "Impressions", "CTR", "Position" ]
      csv << [ "江坂 居酒屋", "https://suelog.jp/areas/suita", 3, 100, "3%", 8 ]
      csv << [ "江坂 居酒屋", "https://suelog.jp/stations/esaka", 2, 100, "2%", 12 ]
      csv << [ "除外", "https://example.com/areas/suita", 1, 100, "1%", 1 ]
    end
    report = SearchConsoleCsvImporter.new(current_file: current, previous_file: previous,
      current_queries_file: gsc_upload(queries), previous_queries_file: gsc_upload(queries), attributes: gsc_attributes(comparison: true)).call
    assert_equal 4, report.query_metrics.count
    row = SearchConsoleQueryOpportunities.new(report).call.sole
    assert row[:page_comparison]
    assert_equal 5, row[:clicks]
    assert_equal 200, row[:impressions]
    assert_equal BigDecimal("10"), row[:position]
    assert_equal 0, row[:click_change]
    assert_equal "/stations/esaka/genre/izakaya", row[:candidate_path]
    assert row[:candidate_unobserved]
    assert row[:near_top]
    assert_equal "duplicate", row[:candidate_reason]
  end

  test "attribute intent keeps genre and never equates daytime opening with daytime drinking" do
    intent = SeoQueryIntent.new
    assert_equal "/stations/esaka/genre/izakaya/equipment/all-you-can-drink", intent.candidate_path("江坂駅 居酒屋 飲み放題")
    assert_equal "/stations/esaka/genre/izakaya/equipment/semi-private-room", intent.candidate_path("江坂 居酒屋 半個室")
    assert_equal "/stations/esaka/genre/izakaya/hours/daytime", intent.candidate_path("江坂 居酒屋 ランチ")
    assert_nil intent.candidate_path("江坂 居酒屋 昼飲み")
    assert_nil intent.candidate_path("江坂 居酒屋 個室 飲み放題")
  end

  test "invalid query imports are atomic and query duplicates are rejected" do
    queries = CSV.generate do |csv|
      csv << [ "Query", "Clicks", "Impressions", "CTR", "Position" ]
      2.times { csv << [ "重複", 1, 100, "1%", 8 ] }
    end
    assert_no_difference [ "SearchConsoleImport.count", "SearchConsolePageMetric.count", "SearchConsoleQueryMetric.count" ] do
      assert_raises(SearchConsoleCsvImporter::InvalidCsv) do
        SearchConsoleCsvImporter.new(current_file: gsc_upload(gsc_csv([ "https://suelog.jp/areas/suita", 1, 100, "1%", 8 ])), current_queries_file: gsc_upload(queries), attributes: gsc_attributes).call
      end
    end
    assert_nil SeoQueryIntent.new.candidate_path("大阪 居酒屋 紙タバコ")
    assert_nil SeoQueryIntent.new.candidate_path("江坂 居酒屋 カフェ 紙タバコ")
  end

  test "plain smoking locality and canonical station aliases resolve without guessing new places" do
    assert_equal "/areas/suita", SeoQueryIntent.new.candidate_path("吹田市 喫煙できる店")
    assert_nil SeoQueryIntent.new.candidate_path("吹田市 公園")
    station = AreaNode.create!(key: "intent-alias-station", name: "江坂駅", kind: "station")
    AreaClosure.create!(ancestor_id: station.id, descendant_id: station.id)
    Shop.approved.pluck(:id).each { |id| ShopAreaMembership.create!(shop_id: id, area_node_id: station.id, source: "manual") }
    Rails.cache.clear
    assert_equal "/stations/esaka/genre/izakaya", SeoQueryIntent.new.candidate_path("江坂駅 居酒屋")
  end
end
