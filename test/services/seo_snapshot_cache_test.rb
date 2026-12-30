require "test_helper"

class SeoSnapshotCacheTest < ActiveSupport::TestCase
  test "concurrent cold requests build a snapshot once and share its result" do
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    calls = Queue.new
    start = Queue.new
    threads = Array.new(5) do
      Thread.new do
        start.pop
        SeoSnapshotCache.fetch("concurrent-seo-test", expires_in: 1.minute) do
          calls << true
          sleep 0.02
          [1, 2, 3]
        end
      end
    end
    5.times { start << true }
    assert_equal [[1, 2, 3]] * 5, threads.map(&:value)
    assert_equal 1, calls.size
  ensure
    threads&.each(&:join)
    Rails.cache = original
  end
end
