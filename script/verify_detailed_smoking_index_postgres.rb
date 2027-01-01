# Run with RAILS_ENV=test and SUELOG_INDEX_TEST_SOCKET pointing to a disposable local PG socket.
raise "test environment required" unless Rails.env.test?
socket = ENV.fetch("SUELOG_INDEX_TEST_SOCKET")
raise "disposable local socket required" unless socket.start_with?("/tmp/suelog-open-ids-")
require Rails.root.join("db/migrate/20270101010000_add_detailed_smoking_lookup_index")
class DetailedIndexVerificationRecord < ActiveRecord::Base
  self.abstract_class = true
end
DetailedIndexVerificationRecord.establish_connection(adapter: "postgresql", host: socket,
  port: 55439, database: "suelog_smoking_index_test", username: "suelog_test", pool: 1)
pool = DetailedIndexVerificationRecord.connection_pool
begin
  pool.with_connection do |connection|
    connection.execute(<<~SQL)
      CREATE TABLE shops (id bigint PRIMARY KEY, approved boolean, on_hold boolean,
        smoking_area integer, smoking_type integer, smoking_area_2 integer, smoking_type_2 integer,
        smoking_unverified boolean, smoking_condition_schedules json, other_payload text)
    SQL
    connection.execute("INSERT INTO shops SELECT n, TRUE, FALSE, 1, 0, 0, 2, FALSE, '{}'::json, repeat('x',500) FROM generate_series(1,18000) n")
    connection.execute(%q{UPDATE shops SET smoking_condition_schedules='{"primary":{"mode":"business"}}'::json WHERE id<=53})
    connection.execute("UPDATE shops SET smoking_condition_schedules='null'::json WHERE id=54")
    connection.execute("UPDATE shops SET smoking_condition_schedules=NULL WHERE id=55")
    connection.execute("UPDATE shops SET smoking_condition_schedules='{ }'::json WHERE id=56")
    connection.execute("UPDATE shops SET approved=FALSE WHERE id=1")
    connection.execute("UPDATE shops SET on_hold=TRUE WHERE id=2")
    connection.execute("CREATE INDEX existing_approval_index ON shops (approved)")
    connection.execute("ANALYZE shops")
    predicate = AddDetailedSmokingLookupIndex::PREDICATE
    # Exact production predicate and projected columns, including the normal ID restriction.
    query = "SELECT id, smoking_area, smoking_type, smoking_area_2, smoking_type_2, smoking_condition_schedules, smoking_unverified FROM shops WHERE #{predicate} AND id IN (#{(1..18000).to_a.join(',')})"
    ids = -> { connection.select_all(query).map { |row| row.fetch("id") }.sort }
    baseline = ids.call
    raise "legacy JSON and moderation fixture mismatch" unless baseline == ((3..53).to_a + [56])
    before = JSON.parse(connection.select_value("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) #{query}")).first
    migration = AddDetailedSmokingLookupIndex.new
    migration.exec_migration(connection, :up)
    migration.exec_migration(connection, :up) # A completed migration can be safely retried.
    connection.execute("ANALYZE shops")
    after = JSON.parse(connection.select_value("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) #{query}")).first
    raise "index changed query results" unless ids.call == baseline
    raise "query planner did not choose the partial index" unless after.to_json.include?(AddDetailedSmokingLookupIndex::NAME)
    connection.execute(%q{UPDATE shops SET smoking_condition_schedules='{"primary":{"mode":"business"}}'::json WHERE id=57})
    raise "new detailed schedule missing" unless ids.call == (baseline + [57]).sort
    connection.execute("UPDATE shops SET smoking_condition_schedules='{}'::json WHERE id=3")
    connection.execute("UPDATE shops SET on_hold=TRUE WHERE id=4")
    connection.execute("DELETE FROM shops WHERE id=5")
    expected = (baseline + [57] - [3,4,5]).sort
    raise "edits, moderation or deletion not reflected" unless ids.call == expected
    migration.exec_migration(connection, :down)
    migration.exec_migration(connection, :down)
    raise "rollback changed query results" unless ids.call == expected
    puts "PostgreSQL detailed-smoking index verification passed: exact results, legacy JSON/NULL, moderation, edits, deletion, idempotent up/down, planner selection."
    puts({ before_ms: before.fetch("Execution Time"), after_ms: after.fetch("Execution Time"), before_blocks: before.fetch("Plan").fetch("Shared Hit Blocks"), after_blocks: after.fetch("Plan").fetch("Shared Hit Blocks") }.to_json)
  end
ensure
  pool.disconnect!
end
