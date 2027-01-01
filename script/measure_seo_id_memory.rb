raise "test environment only" unless Rails.env.test?
mode = ENV.fetch("SEO_IDS_MEASURE_MODE", "packed")
rows, groups = 50_000, 300
sets = Array.new(groups) { mode == "packed" ? SeoIdSet.new : [] }
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
1.upto(rows) do |id|
  24.times { |offset| sets[(id + offset * 17) % groups] << id }
end
sets.each(&:seal) if mode == "packed"
seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
puts({ mode: mode, rows: rows, groups: groups, memberships: sets.sum(&:size),
  checksum: sets.sum { |set| set.sum }, seconds: seconds.round(3),
  serialized_bytes: Marshal.dump(sets).bytesize }.to_json)
