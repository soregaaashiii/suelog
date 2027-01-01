# Local synthetic benchmark only; no production writes or external APIs.
raise "test environment only" unless Rails.env.test?
count = Integer(ENV.fetch("SEO_ADMIN_MEASURE_ROWS", "50000"))
raise "bounded measurement required" unless (1..100_000).cover?(count)
mode = ENV.fetch("SEO_ADMIN_MEASURE_MODE", "bounded")
rows = Array.new(count) do |i|
  { path: "/areas/example-#{i}", url: "https://suelog.jp/areas/example-#{i}", label: "比較テスト#{i}",
    kind: "region", status: "index", reason: "eligible", count: i % 97 }
end
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
if mode == "full"
  expanded = SearchConsolePerformance.new(nil).apply(rows).sort_by { |row| [-row[:count], row[:path]] }
  expanded = SeoPageWorklist.new(nil).apply(expanded)
  selected, total = expanded.first(50), expanded.size
else
  catalog = Object.new
  catalog.define_singleton_method(:each_row) { rows.each }
  selected, total = SeoAdminInventory.new(catalog: catalog, report: nil, page: 1, query: "", kind: "", status: "", reason: "",
    performance: "", sort: "shops_desc", task_status: "", comparison: "").call
end
puts({ mode: mode, rows: count, total: total, selected: selected.map { |row| row[:path] },
  seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(3) }.to_json)
