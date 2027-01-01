# frozen_string_literal: true

# Bounded process-local front cache; the existing shared entry remains the
# authority for expiry. Striped locks coalesce identical simultaneous misses.
class ChoiceResponseCache
  TTL = 30.seconds
  MEMORY = ActiveSupport::Cache::MemoryStore.new(size: 8.megabytes)
  LOCKS = Array.new(64) { Mutex.new }.freeze
  FRAGMENT_LOCKS = Array.new(64) { Mutex.new }.freeze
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
      revision = revision_for(backend)
      local_key = [ revision, key ]
      cached = MEMORY.read(local_key)
      return cached if fresh?(cached)

      LOCKS[key.hash % LOCKS.length].synchronize do
        cached = MEMORY.read(local_key)
        return cached if fresh?(cached)
        entry = backend.fetch(key, expires_in: TTL) do |_cache_key, options|
          previous = Thread.current[:choice_cache_expiry]
          Thread.current[:choice_cache_expiry] = TTL.from_now.to_f
          begin
            payload = yield
            expires_at = Thread.current[:choice_cache_expiry]
            options.expires_in = [ expires_at - Time.current.to_f, 0 ].max
            { payload: payload, expires_at: expires_at }
          ensure
            Thread.current[:choice_cache_expiry] = previous
          end
        end
        remaining = entry.fetch(:expires_at) - Time.current.to_f
        MEMORY.write(local_key, entry, expires_in: remaining) if remaining.positive?
        entry
      end
    end

    # Share expensive counts across different response keys (search aliases,
    # recent choices and breadcrumbs). Keep this bounded and process-local so a
    # cache hit never adds a Solid Cache/DB round trip. A response using an older
    # fragment inherits its expiry; layering caches must not double freshness.
    def fragment(key)
      return yield if Rails.cache.is_a?(ActiveSupport::Cache::NullStore)
      revision = revision_for(Rails.cache)
      local_key = [ revision, :fragment, key ]
      entry = MEMORY.read(local_key)
      unless fresh?(entry)
        entry = FRAGMENT_LOCKS[key.hash % FRAGMENT_LOCKS.length].synchronize do
          cached = MEMORY.read(local_key)
          if fresh?(cached)
            cached
          else
            value = { payload: yield, expires_at: TTL.from_now.to_f }
            MEMORY.write(local_key, value, expires_in: TTL)
            value
          end
        end
      end
      if (expires_at = Thread.current[:choice_cache_expiry])
        Thread.current[:choice_cache_expiry] = [ expires_at, entry.fetch(:expires_at) ].min
      end
      entry.fetch(:payload)
    end

    def clear!
      STATE_LOCK.synchronize { @revision += 1 }
      MEMORY.clear
    end

    private

    def revision_for(backend)
      STATE_LOCK.synchronize do
        unless @backend.equal?(backend)
          @backend = backend
          backend.singleton_class.prepend(BackendInvalidation) unless backend.is_a?(BackendInvalidation)
          @revision += 1
        end
        @revision
      end
    end

    def fresh?(entry)
      entry && entry.fetch(:expires_at) > Time.current.to_f
    end
  end
end
