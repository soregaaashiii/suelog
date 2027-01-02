# frozen_string_literal: true

# Verify real commit/rollback visibility using two LOCAL connections only.
raise "isolated local test database required" unless Rails.env.test? &&
  Shop.connection.adapter_name == "PostgreSQL" &&
  Shop.connection_db_config.database == "suelog_congestion_followup_test" &&
  [ nil, "localhost", "127.0.0.1", "::1" ].include?(Shop.connection_db_config.configuration_hash[:host])

begin
RecommendationCandidateCache.clear!
connection = Shop.connection
peer = PG.connect(dbname: Shop.connection_db_config.database)
origin = Struct.new(:genre, :genre_other, :smoking_area).new("バー", "", "all_smoking")
now = Time.current
id = Shop.insert_all!([ { name: "Local cache verification", address: "Local fixture", genre: "バー", approved: true,
  on_hold: false, smoking_area: Shop.smoking_areas.fetch("all_smoking"), latitude: 34.6, longitude: 135.5,
  created_at: now, updated_at: now } ], returning: %w[id]).rows.first.first
sql = Shop.approved.where(id: id).select(*RecommendationCandidateProjection.columns_for(origin, connection: connection)).to_sql
fetch = lambda do |during = nil|
  RecommendationCandidateCache.fetch(sql, context: [ 34.6, 135.5 ], connection: connection) do |result|
    during&.call
    columns = result.columns.each_with_index.to_h.freeze
    result.rows.map { |values| ShopsController::GeocodedRecommendationRow.new(values, 0.1, columns) }
  end
end
checks = []
first = fetch.call
raise "same snapshot did not reuse" unless first.equal?(fetch.call)
checks << "same_snapshot_hit"
peer.exec_params("UPDATE shops SET genre = 'カフェ' WHERE id = $1", [ id ])
changed = fetch.call
raise "committed edit was stale" unless !changed.equal?(first) && changed.first.fetch("genre_matches") == false
checks << "independent_connection_commit_visible"
connection.transaction do
  Shop.where(id: id).update_all(genre: "バー")
  raise "own uncommitted edit was stale" unless fetch.call.first.fetch("genre_matches") == true
  raise ActiveRecord::Rollback
end
raise "rollback visibility changed" unless fetch.call.first.fetch("genre_matches") == false
checks << "own_write_and_rollback_visible"
RecommendationCandidateCache.clear!
fetch.call(-> { peer.exec_params("UPDATE shops SET genre = 'バー' WHERE id = $1", [ id ]) })
raise "write during preparation reused old rows" unless fetch.call.first.fetch("genre_matches") == true
checks << "mid_read_commit_not_cached_under_old_token"
peer.exec_params("UPDATE shops SET on_hold = TRUE WHERE id = $1", [ id ])
raise "held shop was stale" unless fetch.call.empty?
checks << "visibility_change_immediate"
puts({ checks: checks, ruby: RUBY_VERSION, local_database: true, production_requests: 0, external_requests: 0 }.to_json)
ensure
  Shop.where(id: id).delete_all if id
  peer&.close
  RecommendationCandidateCache.clear!
end
