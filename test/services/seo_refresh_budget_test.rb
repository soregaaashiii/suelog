require "test_helper"

class SeoRefreshBudgetTest < ActiveSupport::TestCase
  test "aggregate schedulers skip busy work without blocking foreground threads" do
    entered, release = Queue.new, Queue.new
    worker = Thread.new { SeoRefreshBudget.exclusive { entered << true; release.pop } }
    Timeout.timeout(2) { entered.pop }
    assert_equal :busy, SeoRefreshBudget.exclusive { flunk "must not run concurrently" }
    assert_equal :request, Thread.new { :request }.value
    release << true
    worker.value
    assert_equal :available, SeoRefreshBudget.exclusive { :available }
    assert_raises(RuntimeError) { SeoRefreshBudget.exclusive { raise "failure" } }
    assert_equal :recovered, SeoRefreshBudget.exclusive { :recovered }
  ensure
    release << true if release
    worker&.join(2)
  end

  test "CPU checkpoints yield only after a slice and never block idle or other request threads" do
    elapsed, pauses = 0.0, []
    active = true
    budget = SeoRefreshBudget.new(pressure: -> { { "running" => 5, "max_threads" => 5, "pool_capacity" => active ? 4 : 5 } },
      sleeper: ->(seconds) { pauses << seconds; elapsed += seconds }, clock: -> { elapsed })
    budget.checkpoint
    assert_empty pauses
    elapsed += 0.021
    budget.checkpoint
    assert_equal [0.01], pauses
    active = false
    elapsed += 0.021
    budget.checkpoint
    assert_equal [0.01], pauses
    Thread.current[:seo_refresh_budget] = budget
    Thread.new { 10.times { SeoRefreshBudget.checkpoint } }.value
    assert_equal [0.01], pauses
    active = true
    100.times { elapsed += 0.021; budget.checkpoint }
    assert_equal 101, pauses.size
    assert pauses.all? { |seconds| seconds == 0.01 }, "continuous traffic still permits progress every slice"
  ensure
    Thread.current[:seo_refresh_budget] = nil
  end

  test "idle server adds no pauses and returns the original value" do
    calls = []
    result = SeoRefreshBudget.run(pressure: -> { { "running" => 5, "max_threads" => 5, "pool_capacity" => 5, "backlog" => 0 } }, sleeper: ->(s) { calls << s }) do
      ActiveRecord::Base.connection.select_value("SELECT 1")
      :unchanged
    end
    assert_equal :unchanged, result
    assert_empty calls
  end

  test "queued foreground requests get priority but a continuous queue cannot starve refresh" do
    elapsed = 0.0
    budget = SeoRefreshBudget.new(pressure: -> { { "running" => 5, "pool_capacity" => 0, "backlog" => 8 } },
      sleeper: ->(s) { elapsed += s }, clock: -> { elapsed })
    budget.after_query(0.2)
    assert_in_delta 2.0, elapsed, 0.00001
    budget.after_query(0.2)
    assert_in_delta 4.0, elapsed, 0.00001
  end

  test "budget resumes as soon as capacity returns and bounds recovery pauses" do
    elapsed = 0.0
    pressure_calls = 0
    budget = SeoRefreshBudget.new(pressure: -> {
      pressure_calls += 1
      pressure_calls < 3 ? { "running" => 5, "pool_capacity" => 0, "backlog" => 1 } : { "running" => 5, "max_threads" => 5, "pool_capacity" => 3, "backlog" => 0 }
    }, sleeper: ->(s) { elapsed += s }, clock: -> { elapsed })
    budget.after_query(10.0)
    assert_in_delta 0.6, elapsed, 0.00001
    budget.after_query(10.0)
    assert_in_delta 1.1, elapsed, 0.00001
  end

  test "only the refresh SQL is paced and its result is unchanged" do
    elapsed = 0.0
    pauses = []
    result = SeoRefreshBudget.run(pressure: -> { { "running" => 5, "pool_capacity" => 4, "max_threads" => 5 } },
      sleeper: ->(s) { pauses << s; elapsed += s }, clock: -> { elapsed }) do
      ActiveRecord::Base.uncached { ActiveRecord::Base.connection.select_value("SELECT 13") }
    end
    assert_equal 13, result
    assert pauses.any?(&:positive?)
    assert_operator elapsed, :<=, 0.5
    assert_nil Thread.current[:seo_refresh_budget]
  end

  test "other threads SQL never sleeps and errors remove the subscriber and local state" do
    pauses = []
    ready, release = Queue.new, Queue.new
    refresher = Thread.new do
      assert_raises(RuntimeError) do
        SeoRefreshBudget.run(pressure: -> { { "running" => 1 } }, sleeper: ->(s) { pauses << Thread.current.object_id }) do
          ready << true
          release.pop
          raise "refresh failed"
        end
      end
      assert_nil Thread.current[:seo_refresh_budget]
    end
    Timeout.timeout(5) { ready.pop }
    ActiveRecord::Base.connection.select_value("SELECT 1")
    assert_empty pauses
    release << true
    refresher.value
    ActiveRecord::Base.connection.select_value("SELECT 1")
    assert_empty pauses
  ensure
    release << true if release
    refresher&.join(2)
  end

  test "invalid pressure is ignored without changing SQL results" do
    budget = SeoRefreshBudget.new(pressure: -> { raise JSON::ParserError }, sleeper: ->(*) { flunk "unknown pressure is not a queue" })
    assert_nil budget.after_query(1)
  end
end
