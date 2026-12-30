# frozen_string_literal: true

# Avoid simultaneous cold snapshot scans in Puma threads. Recheck the shared
# cache after acquiring the lock; unrelated snapshots have separate locks.
class SeoSnapshotCache
  @registry_lock = Mutex.new
  @locks = {}

  def self.fetch(key, expires_in:, &block)
    lock = @registry_lock.synchronize { @locks[key] ||= Mutex.new }
    lock.synchronize do
      Rails.cache.fetch(key, expires_in: expires_in, race_condition_ttl: 30.seconds, &block)
    end
  end
end
