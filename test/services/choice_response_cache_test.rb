require "test_helper"

class ChoiceResponseCacheTest < ActiveSupport::TestCase
  class CountingStore < ActiveSupport::Cache::MemoryStore
    attr_reader :fetches
    def fetch(...)
      @fetches = (@fetches || 0) + 1
      super
    end
  end

  setup do
    @original = Rails.cache
    Rails.cache = CountingStore.new
    ChoiceResponseCache.clear!
  end
  teardown do
    Rails.cache = @original
    ChoiceResponseCache.clear!
  end

  test "simultaneous misses compute once and warm responses do not contact shared backend" do
    entered, release = Queue.new, Queue.new
    calls = Queue.new
    threads = 3.times.map do
      Thread.new do
        ChoiceResponseCache.fetch("same") do
          calls << true
          entered << true
          release.pop
          { results: [ 1, 2 ] }
        end
      end
    end
    Timeout.timeout(3) { entered.pop }
    Timeout.timeout(3) { Thread.pass until threads.all? { |thread| thread.status == "sleep" } }
    assert_equal 1, calls.size, "all concurrent misses wait on one producer"
    release << true
    values = threads.map { |thread| Timeout.timeout(3) { thread.value } }
    assert_equal 1, calls.size
    assert_equal 1, Rails.cache.fetches
    assert values.all? { |entry| entry == values.first }
    assert_equal values.first, ChoiceResponseCache.fetch("same") { flunk "warm result must be reused" }
    assert_equal 1, Rails.cache.fetches
  ensure
    3.times { release << true } if release
    threads&.each { |thread| thread.join(1) }
  end

  test "front cache cannot extend original shared expiry and explicit clear still invalidates" do
    travel_to Time.current.change(usec: 0) do
      Rails.cache.write("old", { payload: [ 1 ], expires_at: 10.seconds.from_now.to_f }, expires_in: 10.seconds)
      assert_equal [ 1 ], ChoiceResponseCache.fetch("old") { flunk }.fetch(:payload)
      travel 11.seconds
      assert_equal [ 2 ], ChoiceResponseCache.fetch("old") { [ 2 ] }.fetch(:payload)
      Rails.cache.clear
      assert_equal [ 3 ], ChoiceResponseCache.fetch("old") { [ 3 ] }.fetch(:payload)
      other = CountingStore.new
      Rails.cache = other
      assert_equal [ 4 ], ChoiceResponseCache.fetch("old") { [ 4 ] }.fetch(:payload)
    end
  end

  test "failed generation does not cache failure or retain the key lock" do
    assert_raises(RuntimeError) { ChoiceResponseCache.fetch("failure") { raise "unavailable" } }
    assert_equal [ 1 ], ChoiceResponseCache.fetch("failure") { [ 1 ] }.fetch(:payload)
  end

  test "shared fragments expire at their original deadline including dependent responses" do
    travel_to Time.current.change(usec: 0) do
      assert_equal [ 1 ], ChoiceResponseCache.fragment("counts") { [ 1 ] }
      travel 20.seconds
      entry = ChoiceResponseCache.fetch("new-response") do
        ChoiceResponseCache.fragment("counts") { flunk "reuse counts" }
      end
      assert_equal [ 1 ], entry.fetch(:payload)
      assert_in_delta 10, entry.fetch(:expires_at) - Time.current.to_f, 0.01
      travel 11.seconds
      assert_equal [ 2 ], ChoiceResponseCache.fetch("new-response") {
        ChoiceResponseCache.fragment("counts") { [ 2 ] }
      }.fetch(:payload)
      Rails.cache.clear
      assert_equal [ 3 ], ChoiceResponseCache.fragment("counts") { [ 3 ] }
      Rails.cache = CountingStore.new
      assert_equal [ 4 ], ChoiceResponseCache.fragment("counts") { [ 4 ] }
    end
  end

  test "failed fragments do not poison responses or leak expiry between requests" do
    assert_raises(RuntimeError) do
      ChoiceResponseCache.fetch("broken") { ChoiceResponseCache.fragment("broken-count") { raise "unavailable" } }
    end
    assert_nil Thread.current[:choice_cache_expiry]
    assert_equal [ 1 ], ChoiceResponseCache.fetch("broken") { ChoiceResponseCache.fragment("broken-count") { [ 1 ] } }.fetch(:payload)
  end
end
