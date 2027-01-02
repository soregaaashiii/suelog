# frozen_string_literal: true

require "digest"
require "json"
require "objspace"

# Reuse only an identical query at an identical live PostgreSQL MVCC snapshot.
# Any committed write conservatively misses. No TTL-based stale serving, shared
# DB cache, background thread, or lock held while executing SQL/preparing rows.
class RecommendationCandidateCache
  MAX_BYTES = 8.megabytes
  RETENTION = 120.0
  LOCK = Mutex.new
  META = CurrentOpenShopIds::META
  META_SQL = CurrentOpenShopIds::META_SQL
  @entries, @bytes = {}, 0
  @counts = Hash.new(0)
  @reported_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  class << self
    def fetch(sql, context:, connection:, &prepare)
      return prepare.call(connection.select_all(sql)) unless connection.adapter_name == "PostgreSQL" && connection.open_transactions.zero?

      connection.uncached do
        before = metadata(connection)
        next prepare.call(connection.select_all(sql)) unless cacheable?(before)
        key = Digest::SHA256.hexdigest(JSON.generate([ sql, context, META.keys.map { |name| before.fetch(name) } ]))
        if (rows = read(key))
          record(:hit)
          next rows
        end
        record(:load)
        rows = prepare.call(connection.select_all(sql))
        # A write during the read or Ruby preparation invalidates this reuse
        # opportunity; never place the newer rows under an older probe token.
        after = metadata(connection)
        write(key, rows) if cacheable?(after) && before == after
        rows
      end
    end

    def clear!
      LOCK.synchronize { @entries.clear; @bytes = 0 }
    end

    private

    def metadata(connection)
      connection.select_one("SELECT #{META_SQL}, pg_current_xact_id_if_assigned()::text AS own_xid, current_setting('transaction_isolation') AS isolation, row_security_active('shops'::regclass) AS row_security", "Recommendation snapshot")
    rescue ActiveRecord::StatementInvalid
      nil # Unavailable metadata falls back to the ordinary fresh read.
    end

    def cacheable?(value)
      value.is_a?(Hash) && META.keys.all? { |key| value.key?(key) } &&
        value.values_at("snapshot", "server_started", "database_name", "database_user", "schemas").all?(&:present?) &&
        value["own_xid"].nil? && value["isolation"] == "read committed" &&
        [ false, "f" ].include?(value["row_security"])
    end

    def read(key)
      LOCK.synchronize do
        entry = @entries.delete(key)
        return unless entry
        if entry.fetch(:expires_at) <= Process.clock_gettime(Process::CLOCK_MONOTONIC)
          @bytes -= entry.fetch(:bytes)
          return
        end
        @entries[key] = entry
        entry.fetch(:rows)
      end
    end

    def write(key, rows)
      bytes = ObjectSpace.memsize_of(rows) + key.bytesize + 512
      # Cached rows have a deliberately small scalar interface, not Shop models
      # or request owners. Freeze all reachable mutable values before sharing.
      rows.each do |row|
        bytes += ObjectSpace.memsize_of(row) + ObjectSpace.memsize_of(row.values)
        row.values.each { |value| bytes += ObjectSpace.memsize_of(value); value.freeze }
        row.values.freeze
        row.columns.each { |name, _index| name.freeze }
        row.columns.freeze
        row.freeze
      end
      bytes += ObjectSpace.memsize_of(rows.first.columns) if rows.any?
      rows.freeze
      return if bytes > MAX_BYTES

      LOCK.synchronize do
        old = @entries.delete(key)
        @bytes -= old.fetch(:bytes) if old
        while @bytes + bytes > MAX_BYTES && @entries.any?
          @bytes -= @entries.shift.last.fetch(:bytes)
        end
        @entries[key] = { rows: rows, bytes: bytes, expires_at: Process.clock_gettime(Process::CLOCK_MONOTONIC) + RETENTION }
        @bytes += bytes
      end
    end

    def record(kind)
      report = LOCK.synchronize do
        @counts[kind] += 1
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        next if now - @reported_at < 60
        result = @counts.merge(bytes: @bytes, entries: @entries.size)
        @counts, @reported_at = Hash.new(0), now
        result
      end
      Rails.logger.info("[RecommendationCandidateCache] #{report.to_json}") if report
    rescue StandardError
      nil
    end
  end
end
