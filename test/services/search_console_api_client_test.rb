require "test_helper"
require "google/apis/searchconsole_v1"

class SearchConsoleApiClientTest < ActiveSupport::TestCase
  test "SDK failures do not expose its original error text" do
    api = Object.new
    api.define_singleton_method(:query_searchanalytic) { |*| raise Google::Apis::ClientError.new("sensitive upstream body", status_code: 403) }
    client = SearchConsoleApi::Client.new
    client.define_singleton_method(:service) { api }
    error = assert_raises(SearchConsoleApi::Client::Failure) do
      client.query(property: "sc-domain:suelog.jp", search_type: "web", day: Date.current-3, dimensions: [ "page" ], offset: 0, limit: 1000)
    end
    assert_equal 403, error.status
    assert_nil error.cause
    assert_not_includes error.message, "sensitive"
    options = Google::Apis::SearchconsoleV1::SearchConsoleService.new.client_options
    assert options.respond_to?(:open_timeout_sec=)
    assert options.respond_to?(:read_timeout_sec=)
  end

  test "official client requests one finalized PT day with bounded page query dimensions" do
    calls = []
    api = Object.new
    api.define_singleton_method(:query_searchanalytic) do |property, request|
      calls << [ property, request ]
      Struct.new(:rows).new([ Struct.new(:keys, :clicks, :impressions, :position).new([ "https://suelog.jp/", "検索" ], 2.0, 10.0, 4.0) ])
    end
    client = SearchConsoleApi::Client.new
    client.define_singleton_method(:service) { api }
    rows = client.query(property: "sc-domain:suelog.jp", search_type: "web", day: Date.new(2026, 12, 20), dimensions: %w[page query], offset: 1000, limit: 1000)
    assert_equal 2.0, rows.sole[:clicks]
    request = calls.sole.last
    assert_equal "2026-12-20", request.start_date
    assert_equal request.start_date, request.end_date
    assert_equal "final", request.data_state
    assert_equal %w[page query], request.dimensions
    assert_equal 1000, request.start_row
    assert_equal 1000, request.row_limit
    assert_equal "byPage", request.aggregation_type
  end
end
