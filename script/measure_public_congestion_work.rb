# frozen_string_literal: true

# Isolated numeric/adapter benchmark, never a production load test.
raise "test environment required" unless Rails.env.test?
require "digest"
mode = ARGV.fetch(0)
raise "baseline or optimized required" unless %w[baseline optimized].include?(mode)
if mode == "baseline"
  source = IO.popen([ "git", "show", "4432584d3d5b0d9e4848e1669791bd7e2c9d3ee6:app/controllers/shops_controller.rb" ], &:read)
  Object.class_eval(source.sub("class ShopsController", "class PreviousShopsController"))
end
count = Integer(ENV.fetch("CONGESTION_BENCH_ROWS", "10000"))
columns = %w[id genre genre_other smoking_area last_confirmed_on created_at latitude longitude]
random = Random.new(48)
values = Array.new(count) do |i|
  [ i + 100, i % 3 == 0 ? "バー" : "カフェ", nil, i % 5 == 0 ? 0 : 1,
    i % 4 == 0 ? nil : "2026-12-#{(i % 28 + 1).to_s.rjust(2, '0')}", "2026-12-01 12:34:56.#{i.to_s.rjust(6, '0')}",
    34.6937 + random.rand(-0.035..0.035), 135.5023 + random.rand(-0.035..0.035) ]
end
origin = Struct.new(:id, :latitude, :longitude, :genre, :genre_other, :smoking_area).new(1, 34.6937, 135.5023, "バー", "", "all_smoking")
open_ids = values.select { |row| row[0].even? }.map(&:first).to_set
clicks = values.to_h { |row| [ row.first, row.first % 7 ] }
Shop.column_names # Warm schema before the adapter stub.
connection = Shop.connection
original = connection.method(:select_all)
connection.define_singleton_method(:select_all) { |*, **| ActiveRecord::Result.new(columns, values) }
measurements = []
results = nil
4.times do
  controller = (mode == "baseline" ? PreviousShopsController : ShopsController).new
  controller.define_singleton_method(:current_open_shop_ids) { open_ids }
  controller.define_singleton_method(:popular_click_counts) { |_| clicks }
  controller.define_singleton_method(:load_recommendation_shops) { |ranked, **| ranked.map(&:id) }
  GC.start
  before = GC.stat(:total_allocated_objects)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  current = %i[nearby_shops_for same_genre_shops_for popular_shops_for].map { |name| controller.send(name, origin) }
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  raise "unstable ranking" if results && current != results
  results = current
  measurements << { seconds: elapsed, allocated_objects: GC.stat(:total_allocated_objects) - before }
end
connection.define_singleton_method(:select_all, original)

projection_columns = %w[id non_smoking_priority confirmed_on_sort created_at_rank_text]
projection_values = Array.new(17704) { |i| [ i + 1, i % 2, i % 10, "2026-12-01 12:34:56.123456" ] }
statistics = projection_values.to_h { |row| [ row[0], { "avg_rating" => row[0] % 5, "reviews_count" => row[0] % 3 } ] }
GC.start
before = GC.stat(:total_allocated_objects)
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
result = ActiveRecord::Result.new(projection_columns, projection_values)
rows = if mode == "baseline"
  result.map { |row| HomeController::ListingRankedShop.new(row.merge(statistics.fetch(row.fetch("id"), {}))) }
else
  index = result.columns.each_with_index.to_h.freeze
  result.rows.map { |row| ListingScalarRow.new(row, index, statistics) }
end
checksum = rows.sum { |row| row.id + row[:confirmed_on_sort].to_i + row[:reviews_count].to_i }
projection = { seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
  allocated_objects: GC.stat(:total_allocated_objects) - before, rows: rows.size, checksum: checksum }
puts({ mode: mode, candidate_rows: count, recommendation: measurements, ids: results, projection: projection,
  production_load_test: false, real_external_requests: 0 }.to_json)
