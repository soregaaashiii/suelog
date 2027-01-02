# frozen_string_literal: true

raise "isolated local test database required" unless Rails.env.test? &&
  Shop.connection.adapter_name == "PostgreSQL" &&
  Shop.connection_db_config.database == "suelog_congestion_followup_test" &&
  [ nil, "localhost", "127.0.0.1", "::1" ].include?(Shop.connection_db_config.configuration_hash[:host])

begin
  peer = PG.connect(dbname: Shop.connection_db_config.database)
  other_build = PG.connect(dbname: Shop.connection_db_config.database)
  connection = Shop.connection
  runtime = SeoSnapshot::DATABASE_LOCKS.fetch(:runtime)
  deploy = SeoSnapshot::DATABASE_LOCKS.fetch(:deploy)
  peer.exec("SELECT pg_advisory_lock(#{runtime})")
  raise "runtime lock did not serialize" if SeoSnapshot.send(:acquire_database_lock, connection, wait: false)
  raise "deploy still waits on runtime" unless SeoSnapshot.send(:acquire_database_lock, connection, wait: true, lock_id: deploy)
  owned = true
  raise "two builds acquired one lock" unless other_build.exec("SELECT pg_try_advisory_lock(#{deploy})").first.values.first == "f"
  connection.select_value("SELECT pg_advisory_unlock(#{deploy})")
  owned = false
  raise "build lock did not release" unless other_build.exec("SELECT pg_try_advisory_lock(#{deploy})").first.values.first == "t"
  puts({ checks: %w[runtime_serialization independent_deploy build_serialization build_unlock],
    production_requests: 0, local_database: true }.to_json)
ensure
  connection&.select_value("SELECT pg_advisory_unlock(#{deploy})") if deploy && owned
  peer&.close
  other_build&.close
end
