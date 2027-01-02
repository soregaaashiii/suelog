# Synthetic enumeration benchmark; test only, no production or external requests.
raise "test environment required" unless Rails.env.test?
begin
source = Object.new
source.define_singleton_method(:published) do |_kind|
  (1..10_000).lazy.map { |i| { "label" => "地域#{i}", "slug" => i.to_s, "kind" => "region" } }
end
source.define_singleton_method(:stats) { |entry| { "count" => entry.fetch("slug").to_i, "facets" => {} } }
source.define_singleton_method(:path) { |entry| "/areas/test-#{entry.fetch('slug')}" }
queries = []
subscriber = ActiveSupport::Notifications.monotonic_subscribe("sql.active_record") { |*, payload| queries << payload[:sql] }
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
rows = PublicAreaStatistics.new(source).rows(kind: "region")
elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
raise "not bounded or incorrectly ordered" unless rows.size == 20 && rows.map { |row| row[:count] } == (9981..10_000).to_a.reverse
raise "request-side query" unless queries.empty?
puts({ synthetic_entries: 10_000, returned_rows: rows.size, query_count: queries.size, seconds: elapsed,
  production_requests: 0, external_requests: 0, retained_ranking_limit: 20 }.to_json)
ensure
  ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
end
