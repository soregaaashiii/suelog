# Synthetic scalar rows only. No production data or database writes.
raise "test environment required" unless Rails.env.test?
mode = ENV.fetch("SEO_SOURCE_MEASURE_MODE", "spool")
count = Integer(ENV.fetch("SEO_SOURCE_MEASURE_ROWS", "50000"))
raise "unsupported mode/size" unless %w[memory spool].include?(mode) && count.between?(1,100_000)
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
source = mode == "spool" ? SeoSourceRows.new : []
begin
  count.times.each_slice(500) do |ids|
    ids.each do |id|
      source << { id: id, approved: true, name: "検証用店舗#{id}", address: "検証用住所#{id}",
        genre: "カフェ", smoking_type: 1, smoking_area: 0, opening_hours_text: "営業時間#{id}",
        opening_hours_json: { "monday" => { "open" => "10:00", "close" => "20:00" } },
        smoking_condition_schedules: { "primary" => { "mode" => "business", "situation_note" => "x" * 1024 } } }
    end
  end
  source.seal if mode == "spool"
  # Replay, like the existing independent SEO classifiers, without DB rereads.
  sums = 3.times.map { source.sum { |row| row.fetch(:id) } }
  raise "source mismatch" unless sums == [count*(count-1)/2]*3
  puts({mode:mode,rows:count,replays:3,checksum:sums.first,seconds:(Process.clock_gettime(Process::CLOCK_MONOTONIC)-started).round(3)}.to_json)
ensure
  source.close if mode == "spool"
end
