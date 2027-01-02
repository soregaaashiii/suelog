# frozen_string_literal: true

# Release-only recovery. Never cancel a query or a foreground transaction:
# only this application's SEO lock owner, idle in a SELECT transaction for
# over fifteen minutes, can prevent a required deployment build indefinitely.
class SeoSnapshotLockRecovery
  def self.recover(connection, lock_id: SeoSnapshot::DATABASE_LOCKS.fetch(:runtime))
    raise ArgumentError, "unknown SEO lock" unless SeoSnapshot::DATABASE_LOCKS.value?(lock_id)
    rows = connection.select_all(<<~SQL)
      SELECT pg_terminate_backend(a.pid) AS terminated
      FROM pg_stat_activity a
      WHERE a.pid <> pg_backend_pid()
        AND a.datname = current_database() AND a.usename = current_user
        AND a.backend_type = 'client backend'
        AND a.state = 'idle in transaction'
        AND a.state_change < clock_timestamp() - INTERVAL '15 minutes'
        AND a.query ~ '^SELECT '
        AND EXISTS (
          SELECT 1 FROM pg_locks l WHERE l.pid = a.pid
            AND l.locktype = 'advisory' AND l.granted
            AND l.classid = 0 AND l.objid = #{lock_id} AND l.objsubid = 1
        )
    SQL
    recovered = rows.count { |row| ActiveModel::Type::Boolean.new.cast(row["terminated"]) }
    Rails.logger.warn("[SeoSnapshot] recovered_stalled_refresh_connections=#{recovered}") if recovered.positive?
    recovered
  end
end
