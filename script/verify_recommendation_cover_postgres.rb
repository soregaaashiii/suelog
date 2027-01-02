# Disposable local PostgreSQL only; no production or external requests.
raise "test environment required" unless Rails.env.test?
config = Shop.connection_db_config
raise "local disposable database required" unless config.database == "suelog_congestion_followup_test" &&
  Shop.connection.adapter_name == "PostgreSQL" && (Shop.connection.raw_connection.host.to_s.start_with?("/") || %w[localhost 127.0.0.1 ::1].include?(Shop.connection.raw_connection.host))
require Rails.root.join("db/migrate/20270102000200_add_public_recommendation_cover_index")
connection = Shop.connection
migration = AddPublicRecommendationCoverIndex.new
migration.down
Shop.update_all(approved: false)
now = Time.utc(2027, 1, 2, 12)
random = Random.new(3405)
17_700.times.each_slice(500) do |batch|
  Shop.insert_all!(batch.map do |i|
    { name: "Index fixture #{i}", address: "Local fixture", genre: i.even? ? "居酒屋" : "カフェ", genre_other: i % 3 == 0 ? "和食" : nil,
      latitude: i < 100 ? 34.69 : 34.69 + random.rand(-0.08..0.08), longitude: i < 100 ? 135.50 : 135.50 + random.rand(-0.08..0.08),
      smoking_area: i % 4 == 0 ? 0 : 1, approved: true, on_hold: false,
      last_confirmed_on: i % 3 == 0 ? Date.new(2026, 12, 1) : nil, created_at: now + i, updated_at: now }
  end)
end
connection.execute("VACUUM ANALYZE shops")
origin = Shop.approved.first
origin.latitude, origin.longitude, origin.genre, origin.genre_other, origin.smoking_area = 34.69, 135.50, "居酒屋", "和食", "all_smoking"
run = lambda do
  controller = ShopsController.new
  controller.define_singleton_method(:current_open_shop_ids) { Set.new(Shop.approved.where("id % 2 = 0").pluck(:id)) }
  controller.define_singleton_method(:popular_click_counts) { |ids| ids.to_h { |id| [ id, id % 7 ] } }
  controller.define_singleton_method(:load_recommendation_shops) { |rows, **| rows.map(&:id) }
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  data = %i[nearby_shops_for same_genre_shops_for popular_shops_for].map { |method| controller.send(method, origin) }
  [ data, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started ]
end
before = run.call
migration.up
migration.up # idempotent retry
connection.execute("ANALYZE shops")
after = run.call
raise "recommendation results changed" unless before.first == after.first
sql = <<~SQL
  SELECT id, genre, genre_other, smoking_area, last_confirmed_on, created_at, latitude, longitude FROM shops
  WHERE approved = TRUE AND on_hold = FALSE AND id <> #{origin.id.to_i}
    AND latitude BETWEEN 34.65 AND 34.74 AND longitude BETWEEN 135.45 AND 135.56
SQL
plan = JSON.parse(connection.select_value("EXPLAIN (FORMAT JSON) #{sql}"))
node_types = []
visit = ->(node) { node_types << [ node["Node Type"], node["Index Name"] ]; Array(node["Plans"]).each { |child| visit.call(child) } }
visit.call(plan.first.fetch("Plan"))
raise "covering index not used" unless node_types.any? { |type, name| type == "Index Only Scan" && name == AddPublicRecommendationCoverIndex::NAME }
# Rows with identical documented ranking keys have no explicit ID tie-breaker.
# PostgreSQL may return those ties in a different order after any plan change.
# Check their priorities, while the unique-key fixture above requires exact IDs.
migration.down
connection.execute("UPDATE shops SET created_at = TIMESTAMP '2027-01-02 12:00:00' + (id % 17700) * INTERVAL '1 microsecond' WHERE approved = TRUE")
connection.execute("VACUUM ANALYZE shops")
tied_before = run.call.first
migration.up
tied_after = run.call.first
scores = lambda do |results|
  results.first(2).map do |ids|
    by_id = Shop.where(id: ids).pluck(:id, :last_confirmed_on, :created_at).to_h { |id, confirmed, created| [ id, [ id.even? ? 0 : 1, confirmed.present? ? 0 : 1, -created.to_i ] ] }
    ids.map { |id| by_id.fetch(id) }
  end
end
raise "tied ranking priorities changed" unless scores.call(tied_before) == scores.call(tied_after) && tied_before.last == tied_after.last
puts({ fixture_shops: 17700, ranking_results_equal: true, includes_coincident_coordinates_and_microsecond_ties: true, before_seconds: before.last, after_seconds: after.last, plan: node_types, idempotent: true, production_requests: 0 }.to_json)
