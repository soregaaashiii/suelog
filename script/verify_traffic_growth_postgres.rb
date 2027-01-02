# Rebuild this explicitly named disposable LOCAL database only. SQLite schema
# dumps use json; production migrations use jsonb for indexed JSON values.
raise "local test environment required" unless Rails.env.test?
config = Shop.connection_db_config
raise "disposable local database required" unless config.database == "suelog_congestion_followup_test" &&
  [ nil, "localhost", "127.0.0.1", "::1" ].include?(config.configuration_hash[:host]) && Shop.connection.adapter_name == "PostgreSQL"
connected_host = Shop.connection.raw_connection.host.to_s
raise "nonlocal socket/host" unless connected_host.start_with?("/") || %w[localhost 127.0.0.1 ::1].include?(connected_host)
raise "at least one test file required" if ARGV.empty?
files = ARGV.map do |path|
  raise "test path required" unless path.match?(%r{\Atest/(services|integration)/[a-z0-9_]+_test\.rb\z})
  Rails.root.join(path)
end
# Avoid Rails automatically trying to load the SQLite dump into PostgreSQL.
# This affects this verification process only, never application configuration.
ActiveRecord.maintain_test_schema = false
source = Rails.root.join("db/schema.rb").read.gsub(/t\.json\s/, "t.jsonb ")
ActiveRecord::Schema.verbose = false
Object.class_eval(source, "disposable-postgresql-schema", 1)
$LOAD_PATH.unshift Rails.root.join("test").to_s
files.each { |path| require path }
