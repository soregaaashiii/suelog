# frozen_string_literal: true

# Bounded process-local front cache; the existing shared entry remains the
# authority for expiry. Striped locks coalesce identical simultaneous misses.
class ChoiceResponseCache
  TTL = 30.seconds
  MEMORY = ActiveSupport::Cache::MemoryStore.new(size: 8.megabytes)
  LOCKS = Array.new(64) { Mutex.new }.freeze
  STATE_LOCK = Mutex.new
  @revision = 0

  module BackendInvalidation
    def clear(...)
      super
    ensure
      ChoiceResponseCache.clear!
    end
  end

  class << self
    def fetch(key)
      backend = Rails.cache
      if backend.is_a?(ActiveSupport::Cache::NullStore)
        return backend.fetch(key, expires_in: TTL) { { payload: yield, expires_at: TTL.from_now.to_f } }
      end
      revision = STATE_LOCK.synchronize do
        unless @backend.equal?(backend)
          @backend = backend
          backend.singleton_class.prepend(BackendInvalidation) unless backend.is_a?(BackendInvalidation)
          @revision += 1
        end
        @revision
      end
      local_key = [revision, key]
      cached = MEMORY.read(local_key)
      return cached if fresh?(cached)

      LOCKS[key.hash % LOCKS.length].synchronize do
        cached = MEMORY.read(local_key)
        return cached if fresh?(cached)
        entry = backend.fetch(key, expires_in: TTL) do
          { payload: yield, expires_at: TTL.from_now.to_f }
        end
        remaining = entry.fetch(:expires_at) - Time.current.to_f
        MEMORY.write(local_key, entry, expires_in: remaining) if remaining.positive?
        entry
      end
    end

    def clear!
      STATE_LOCK.synchronize { @revision += 1 }
      MEMORY.clear
    end

    private

    def fresh?(entry)
      entry && entry.fetch(:expires_at) > Time.current.to_f
    end
  end
end
