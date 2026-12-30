require "test_helper"
require "stringio"
require Rails.root.join("lib/request_wait_diagnostics")

class RequestWaitDiagnosticsTest < ActiveSupport::TestCase
  test "timing preserves status headers streaming body and exceptions without DB access" do
    body = Object.new
    original = { "server-timing" => "db;dur=2", "location" => "/shops/1" }.freeze
    middleware = RequestWaitDiagnostics.new(->(_) { [302, original, body] })
    queries = []
    callback = ->(*args) { queries << args.last[:sql] }
    result = nil
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { result = middleware.call({}) }
    assert_equal 302, result[0]
    assert_same body, result[2]
    assert_equal "/shops/1", result[1]["location"]
    assert_match(/db;dur=2, app;dur=\d/, result[1]["server-timing"])
    assert_equal "db;dur=2", original["server-timing"]
    assert_empty queries
    error = Class.new(StandardError)
    assert_raises(error) { RequestWaitDiagnostics.new(->(_) { raise error }).call({}) }
  end

  test "missing malformed future and stale proxy clocks remain unknown" do
    middleware = RequestWaitDiagnostics.new(->(_) { [200, {}, []] })
    [nil, "bad", "0", "t=1700000100", "t=1699999000", "NaN"].each do |value|
      assert_nil middleware.send(:proxy_wait_ms, { "HTTP_X_REQUEST_START" => value }, 1_700_000_000.0)
    end
    %w[t=1699999998.5 1699999998500 1699999998500000].each do |value|
      assert_equal 1500.0, middleware.send(:proxy_wait_ms, { "HTTP_X_REQUEST_START" => value }, 1_700_000_000.0)
    end
  end

  test "slow diagnostics exclude paths parameters cookies and user identifiers" do
    output = StringIO.new
    now = Time.now.to_f
    env = { "HTTP_X_REQUEST_START" => "t=#{now - 2}", "action_dispatch.request_id" => "test-id",
      "QUERY_STRING" => "secret=yes", "HTTP_COOKIE" => "secret-cookie", "REMOTE_ADDR" => "secret-ip" }
    previous = Rails.logger
    Rails.logger = Logger.new(output)
    RequestWaitDiagnostics.new(->(_) { [200, {}, []] }).call(env)
    assert_includes output.string, "[RequestWait]"
    assert_includes output.string, "test-id"
    assert_includes output.string, '"proxy_timestamp_verified":false'
    refute_match(/secret|REMOTE_ADDR|HTTP_COOKIE/, output.string)
  ensure
    Rails.logger = previous
  end
end
