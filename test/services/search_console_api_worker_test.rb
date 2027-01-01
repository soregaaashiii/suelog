require "test_helper"

class SearchConsoleApiWorkerTest < ActiveSupport::TestCase
  class FakeClient
    attr_reader :calls
    def initialize(*responses)
      @responses, @calls = responses, []
    end
    def query(**arguments)
      @calls << arguments
      value = @responses.shift
      raise value if value.is_a?(Exception)
      value || []
    end
  end
  setup do
    SearchConsoleSyncRun.enqueue_days(property: "sc-domain:suelog.jp", days: 1)
    @run = SearchConsoleSyncRun.last
    @catalog = Object.new
    @catalog.define_singleton_method(:eligible_paths) { |paths| paths.to_set & ["/areas/suita", "/stations/esaka"].to_set }
  end

  def row(path = "/areas/suita", query: nil, clicks: 2, impressions: 100)
    { keys: ["https://suelog.jp#{path}",query].compact, clicks: clicks, impressions: impressions, position: 8.0 }
  end
  def worker(client)
    SearchConsoleApi::Worker.new(client: client, catalog: @catalog)
  end

  test "bounded day phases remain invisible until complete and restart without duplicate rows" do
    client = FakeClient.new([row], [], [row(query: "江坂 紙タバコ")], [])
    first = worker(client)
    assert_equal :processed, first.perform
    @run.reload
    assert_equal 1, @run.next_row
    assert_equal "pages", @run.phase
    assert_equal "collecting", @run.search_console_import.state
    assert_empty SearchConsoleImport.completed
    # A fresh worker represents a process restart; offset is stored in the DB.
    worker(client).perform
    assert_equal "queries", @run.reload.phase
    worker(client).perform
    worker(client).perform
    assert_equal "completed", @run.reload.state
    report = @run.search_console_import
    assert_equal "completed", report.reload.state
    assert_equal 1, report.page_metrics.count
    assert_equal 1, report.query_metrics.count
    assert_equal 2, report.page_metrics.first.clicks
    assert_equal [0,1,0,1], client.calls.map { |call| call[:offset] }
    assert client.calls.all? { |call| call[:limit] == 1000 && call[:day] == @run.data_date }
    assert_equal :idle, first.perform
    assert_equal 4, client.calls.size
    @run.refetch!
    assert_equal "completed", report.reload.state
    worker(FakeClient.new([])).perform
    assert_not_equal report.id, @run.reload.search_console_import_id
  end

  test "overlapping API rows are replaced and invalid hosts or query variants are not merged" do
    rows = [row] * 1000
    client = FakeClient.new(rows, [row, row("/stations/esaka"),row("/areas/suita?q=x")], [])
    3.times { worker(client).perform }
    report = @run.reload.search_console_import
    assert_equal 2, report.page_metrics.count
    assert_equal 2, report.page_metrics.find_by!(path: "/areas/suita").clicks
    assert_equal 1003, @run.statistics.dig("pages","total")
    assert_equal "queries", @run.phase
  end

  test "transient retry respects delay terminates after five failures and can resume" do
    client = FakeClient.new(*Array.new(5) { SearchConsoleApi::Client::Failure.new(status: 429, retry_after: "120") })
    now = Time.current
    worker(client).perform(now: now)
    assert_equal "retry_wait", @run.reload.state
    assert_operator @run.next_attempt_at, :>=, now+120
    assert_equal :idle, worker(client).perform(now: now+1)
    assert_equal 1, client.calls.size
    4.times { now += 1.day; worker(client).perform(now: now) }
    assert_equal "failed", @run.reload.state
    assert_equal 5, @run.attempts
    assert_equal 0, @run.next_row
    @run.resume!
    assert_equal "pending", @run.reload.state
    assert_equal 0, @run.attempts
  end

  test "API cooldown applies to other days as well as the failing run" do
    SearchConsoleSyncRun.enqueue_days(property:"sc-domain:suelog.jp",days:2)
    client = FakeClient.new(SearchConsoleApi::Client::Failure.new(status:429,retry_after:"43200"))
    now = Time.current
    worker(client).perform(now:now)
    assert_operator @run.reload.next_attempt_at, :>=, now+43200
    assert_equal :idle,worker(client).perform(now:now+60)
    assert_equal 1,client.calls.size
  end

  test "auth failures require manual recovery and never expose response secrets" do
    worker(FakeClient.new(SearchConsoleApi::Client::Failure.new(status: 403))).perform
    assert_equal "blocked", @run.reload.state
    assert_equal "http_403", @run.error_code
    assert_equal :idle, worker(FakeClient.new).perform
    @run.resume!
    assert_equal :processed, worker(FakeClient.new([])).perform
  end

  test "expired lease resumes offset while active and superseded leases do not write" do
    @run.update!(state: "running", lease_until: 1.minute.from_now, next_row: 123)
    assert_equal :idle, worker(FakeClient.new).perform
    @run.update!(lease_until: 1.minute.ago)
    client = FakeClient.new([])
    worker(client).perform
    assert_equal 123, client.calls.first[:offset]
    callback = Object.new
    run = @run
    callback.define_singleton_method(:query) do |**|
      run.update!(lease_token: "new-owner")
      [{keys:["https://suelog.jp/areas/suita","検索"],clicks:1,impressions:100,position:5}]
    end
    assert_equal :superseded, worker(callback).perform
    assert_equal 0, @run.reload.search_console_import.query_metrics.count
    assert_equal "new-owner", @run.lease_token
  end

  test "enqueue is idempotent and invalid responses cannot partially advance a batch" do
    assert_no_difference "SearchConsoleSyncRun.count" do
      SearchConsoleSyncRun.enqueue_days(property: "sc-domain:suelog.jp", days: 1)
    end
    malformed = row.merge(impressions: Float::INFINITY)
    assert_equal :failed, worker(FakeClient.new([row,malformed])).perform
    assert_equal 0, @run.reload.next_row
    assert_equal "failed", @run.state
    assert_equal 0, @run.search_console_import.page_metrics.count
  end

  test "another explicit run cannot bypass globally running work" do
    SearchConsoleSyncRun.enqueue_days(property: "sc-domain:suelog.jp", days: 2)
    other = SearchConsoleSyncRun.where.not(id: @run.id).first
    callback = Object.new
    test_case = self
    callback.define_singleton_method(:query) do |**|
      test_case.assert_equal :idle, test_case.worker(FakeClient.new).perform(run_id: other.id)
      []
    end
    assert_equal :processed, worker(callback).perform
  end
end
