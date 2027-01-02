require "test_helper"
require "google/apis/searchconsole_v1"
require "tmpdir"
require "csv"

class SearchConsoleQueryTotalsTest < ActiveSupport::TestCase
  Row = Struct.new(:keys, :clicks, :impressions, :position, :ctr)

  test "query CTR and position use impression weights and preserve unknown rates" do
    rows = [ Row.new([ "条件", "https://suelog.jp/a" ], 10, 100, 20, 0.1), Row.new([ "条件", "https://suelog.jp/b" ], 0, 900, 2, 0) ]
    totals = SearchConsoleQueryTotals.call(rows).fetch("条件")
    assert_equal 10, totals[:clicks]
    assert_equal 1000, totals[:impressions]
    assert_in_delta 0.01, totals[:ctr]
    assert_in_delta 3.8, totals[:position]
    unknown = SearchConsoleQueryTotals.call([ Row.new([ "未計測" ], 0, 0, nil, nil) ]).fetch("未計測")
    assert_nil unknown[:ctr]
    assert_nil unknown[:position]
    assert_raises(ArgumentError) { SearchConsoleQueryTotals.call([ Row.new([ "不正" ], 3, 1, 2, nil) ]) }
  end

  test "existing export script writes weighted CSV and explicit PT period without live API" do
    rows = [ Row.new([ "条件", "https://suelog.jp/a" ], 10, 100, 20, 0.1), Row.new([ "条件", "https://suelog.jp/b" ], 0, 900, 2, 0) ]
    requests = []
    api = Object.new
    api.define_singleton_method(:authorization=) { |_| nil }
    api.define_singleton_method(:query_searchanalytic) do |property, request|
      requests << [ property, request ]
      Struct.new(:rows).new(rows)
    end
    names = %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET GOOGLE_REFRESH_TOKEN GSC_INSIGHTS_OUTPUT_DIR]
    saved = names.to_h { |key| [ key, ENV[key] ] }
    originals = [ Google::Apis::SearchconsoleV1::SearchConsoleService, Google::Auth::UserRefreshCredentials ].to_h { |klass| [ klass, klass.method(:new) ] }
    output = $stdout
    existing_site = Object.const_get(:SITE_URL) if Object.const_defined?(:SITE_URL)
    begin
      originals.keys.each { |klass| klass.define_singleton_method(:new) { |**| klass == Google::Apis::SearchconsoleV1::SearchConsoleService ? api : Object.new } }
      Dir.mktmpdir("seo-export-test") do |directory|
        ENV["GSC_INSIGHTS_OUTPUT_DIR"] = directory
        %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET GOOGLE_REFRESH_TOKEN].each { |key| ENV[key] = "test-value" }
        $stdout = StringIO.new
        load Rails.root.join("script/fetch_gsc_insights.rb")
        row = CSV.read(File.join(directory, "gsc_queries.csv"), headers: true).first
        assert_equal "0.01", row["ctr"]
        assert_equal "3.8", row["position"]
        metadata = JSON.parse(File.read(File.join(directory, "gsc_metadata.json")))
        assert_equal "America/Los_Angeles", metadata["timezone"]
        assert_equal 27, (Date.parse(metadata["end_date"]) - Date.parse(metadata["start_date"])).to_i
        assert_equal 2, metadata["rows"]
        assert_equal "final", requests.sole.last.data_state
      end
    ensure
      $stdout = output
      originals.each { |klass, method| klass.define_singleton_method(:new, method) }
      saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
      Object.send(:remove_const, :SITE_URL) if Object.const_defined?(:SITE_URL)
      Object.const_set(:SITE_URL, existing_site) if existing_site
    end
  end
end
