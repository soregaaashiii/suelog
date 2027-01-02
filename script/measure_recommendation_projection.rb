# frozen_string_literal: true

# A local PostgreSQL fixture benchmark, never a production load generator.
raise "isolated local test database required" unless Rails.env.test? &&
  Shop.connection.adapter_name == "PostgreSQL" &&
  Shop.connection_db_config.database == "suelog_congestion_followup_test" &&
  [ nil, "localhost", "127.0.0.1", "::1" ].include?(Shop.connection_db_config.configuration_hash[:host])

source = IO.popen([ "git", "show", "a756af08fbb539c7d496446985cbd022ecb910da:app/controllers/shops_controller.rb" ], &:read)
Object.class_eval(source.sub("class ShopsController", "class PriorProjectionShopsController"))
connection = Shop.connection
count = 10_000
# This connection-private table shadows the ordinary fixture table. It vanishes
# on disconnect and never writes real shops, events, external links or sequences.
connection.execute("CREATE TEMP TABLE shops (LIKE public.shops INCLUDING DEFAULTS)")
connection.execute(<<~SQL)
  INSERT INTO shops (id, name, address, approved, on_hold, genre, genre_other, smoking_area,
    last_confirmed_on, created_at, updated_at, latitude, longitude)
  SELECT i+100, 'Benchmark', 'Local fixture', TRUE, FALSE,
    CASE WHEN i % 3 = 0 THEN 'バー' ELSE 'カフェ' END, NULL,
    CASE WHEN i % 5 = 0 THEN 0 ELSE 1 END,
    CASE WHEN i % 4 = 0 THEN NULL ELSE DATE '2026-12-01' + i % 28 END,
    TIMESTAMP '2026-12-01 12:34:56' + i * INTERVAL '1 microsecond',
    TIMESTAMP '2026-12-01 12:34:56',
    34.6937 + sin(i::float) * 0.025, 135.5023 + cos(i::float) * 0.025
  FROM generate_series(0, #{count - 1}) i
SQL
Shop.column_names
origin = Struct.new(:id, :latitude, :longitude, :genre, :genre_other, :smoking_area).new(1, 34.6937, 135.5023, "バー", "", "all_smoking")
open_ids = (100...(100 + count)).select(&:even?).to_set
clicks = (100...(100 + count)).to_h { |id| [ id, id % 7 ] }
measurements = { prior: [], current: [] }
expected = nil
6.times do
  { prior: PriorProjectionShopsController, current: ShopsController }.each do |label, klass|
    RecommendationCandidateCache.clear!
    controller = klass.new
    controller.define_singleton_method(:current_open_shop_ids) { open_ids }
    controller.define_singleton_method(:popular_click_counts) { |_| clicks }
    controller.define_singleton_method(:load_recommendation_shops) { |ranked, **| ranked.map(&:id) }
    GC.start
    before = GC.stat(:total_allocated_objects)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    actual = Shop.uncached { %i[nearby_shops_for same_genre_shops_for popular_shops_for].map { |method| controller.send(method, origin) } }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    expected ||= actual
    raise "changed recommendation IDs/order" unless expected == actual
    measurements.fetch(label) << { seconds: elapsed, allocated_objects: GC.stat(:total_allocated_objects) - before }
  end
end
hits = []
6.times do
  controller = ShopsController.new
  controller.define_singleton_method(:current_open_shop_ids) { open_ids }
  controller.define_singleton_method(:popular_click_counts) { |_| clicks }
  controller.define_singleton_method(:load_recommendation_shops) { |ranked, **| ranked.map(&:id) }
  before = GC.stat(:total_allocated_objects)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  actual = Shop.uncached { %i[nearby_shops_for same_genre_shops_for popular_shops_for].map { |method| controller.send(method, origin) } }
  raise "changed cached recommendation IDs/order" unless expected == actual
  hits << { seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, allocated_objects: GC.stat(:total_allocated_objects) - before }
end
puts({ candidate_rows: count, measurements: measurements, cached: hits, ids: expected,
  ruby: RUBY_VERSION, postgres: connection.database_version.to_s,
  production_requests: 0, external_requests: 0 }.to_json)
