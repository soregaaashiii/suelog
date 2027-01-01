require "test_helper"
require_relative "../support/search_console_test_helpers"

class SeoAdminInventoryTest < ActiveSupport::TestCase
  include SearchConsoleTestHelpers
  setup { seed_gsc_catalog }
  teardown { close_gsc_files }

  test "bounded inventory preserves existing filter sorting counts and later pages" do
    report = SearchConsoleCsvImporter.new(current_file: gsc_upload(gsc_csv(
      ["https://suelog.jp/areas/suita", 2, 400, "0.5%", 13],
      ["https://suelog.jp/areas/suita/genre/izakaya", 10, 200, "5%", 5])), attributes: gsc_attributes).call
    catalog = SearchConsolePageCatalog.new(report: report)
    assert_equal catalog.rows.map { |row| row[:path] }.sort, catalog.each_row.map { |row| row[:path] }.sort
    [["priority", ""], ["impressions_desc", "with_data"], ["ctr_asc", "low_ctr"], ["url", "no_data"], ["shops_desc", ""], ["shops_asc", ""]].each do |sort, filter|
      [1, 2].each do |page|
        expected = catalog.search(sort: sort)
        expected = SearchConsolePerformance.new(report).apply(expected, filter: filter, sort: sort)
        expected = SeoPageWorklist.new(report).apply(expected)
        actual, total = SeoAdminInventory.new(catalog: catalog, report: report, page: page, query: "", kind: "", status: "", reason: "",
          performance: filter, sort: sort, task_status: "", comparison: "").call
        assert_equal expected.size, total, "#{sort} #{filter}"
        assert_equal expected.drop((page-1)*50).first(50), actual, "#{sort} #{filter} page #{page}"
      end
    end
  end
end
