require "test_helper"
require "stringio"
require Rails.root.join("lib/request_wait_diagnostics")

class RequestWaitDiagnosticsTest < ActiveSupport::TestCase
  test "timing preserves status headers streaming body and exceptions without DB access" do
    body = Object.new
    original = { "server-timing" => "db;dur=2", "location" => "/shops/1" }.freeze
    middleware = RequestWaitDiagnostics.new(->(_) { [ 302, original, body ] })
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
    middleware = RequestWaitDiagnostics.new(->(_) { [ 200, {}, [] ] })
    [ nil, "bad", "0", "t=1700000100", "t=1699999000", "NaN" ].each do |value|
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
    RequestWaitDiagnostics.new(->(_) { [ 200, {}, [] ] }).call(env)
    assert_includes output.string, "[RequestWait]"
    assert_includes output.string, "test-id"
    assert_includes output.string, '"proxy_timestamp_verified":false'
    refute_match(/secret|REMOTE_ADDR|HTTP_COOKIE/, output.string)
  ensure
    Rails.logger = previous
  end
  test "bounded SQL summaries isolate request threads and never expose query text" do
    output = StringIO.new
    previous = Rails.logger
    Rails.logger = Logger.new(output)
    signal = -> { ActiveSupport::Notifications.instrument("sql.active_record", name: "Shop Pluck", sql: "SELECT opening_hours_json FROM shops WHERE name='secret-name'", row_count: 123) { } }
    app = ->(_) do
      Thread.new { signal.call }.value
      9.times { signal.call }
      [ 200, {}, [] ]
    end
    env = { "REQUEST_METHOD" => "GET", "PATH_INFO" => "/shops/1", "HTTP_X_REQUEST_START" => "t=#{Time.now.to_f - 2}" }
    RequestWaitDiagnostics.new(app).call(env)
    message = output.string.lines.find { |line| line.include?("[RequestWait]") }
    data = JSON.parse(message[message.index("{")..])
    assert_equal 5, data.fetch("queries").size
    assert_equal [ "shop_schedules" ], data.fetch("queries").map { |q| q.fetch("kind") }.uniq
    assert_equal [ 123 ], data.fetch("queries").map { |q| q.fetch("rows") }.uniq
    refute_match(/secret-name|SELECT|opening_hours_json/, output.string)
  ensure
    Rails.logger = previous
  end

  test "congestion locations are bounded rate limited and contain no request secrets or SQL" do
    output = StringIO.new
    previous = Rails.logger
    Rails.logger = Logger.new(output)
    middleware = RequestWaitDiagnostics.new(->(_) { [ 200, {}, [] ] })
    middleware.define_singleton_method(:puma_stats) { { "backlog" => 7, "running" => 5 } }
    env = { "HTTP_X_REQUEST_START" => "t=#{Time.now.to_f - 2}", "QUERY_STRING" => "secret-parameter", "HTTP_COOKIE" => "secret-cookie" }
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] }, "sql.active_record") do
      2.times { assert_equal 200, middleware.call(env)[0] }
    end
    lines = output.string.lines.grep(/\[RuntimeContention\]/)
    assert_equal 1, lines.size
    data = JSON.parse(lines.first[lines.first.index("{")..])
    assert_operator data.fetch("threads").size, :<=, 24
    assert data.fetch("threads").all? { |thread| thread.fetch("frames").size <= 8 }
    refute_match(/secret-parameter|secret-cookie|SELECT|REMOTE_ADDR/, output.string)
    assert_empty queries
  ensure
    Rails.logger = previous
  end
end
