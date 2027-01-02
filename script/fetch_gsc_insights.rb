# /Users/kawamuratakuya/dev/suelog/script/fetch_gsc_insights.rb
# frozen_string_literal: true

require "csv"
require "fileutils"
require "json"
require "google/apis/searchconsole_v1"
require "googleauth"

SITE_URL = "sc-domain:suelog.jp"

client_id = ENV.fetch("GOOGLE_CLIENT_ID").strip
client_secret = ENV.fetch("GOOGLE_CLIENT_SECRET").strip
refresh_token = ENV.fetch("GOOGLE_REFRESH_TOKEN").strip

authorizer =
  Google::Auth::UserRefreshCredentials.new(
    client_id: client_id,
    client_secret: client_secret,
    scope: [
      "https://www.googleapis.com/auth/webmasters.readonly"
    ],
    refresh_token: refresh_token
  )

service = Google::Apis::SearchconsoleV1::SearchConsoleService.new
service.authorization = authorizer

output_dir = Pathname(ENV.fetch("GSC_INSIGHTS_OUTPUT_DIR", Rails.root.join("tmp/insights").to_s))
FileUtils.mkdir_p(output_dir)

queries_csv =
  output_dir.join("gsc_queries.csv")

query_pages_csv =
  output_dir.join("gsc_query_pages.csv")

end_day = SearchConsoleApi::Config.available_date
start_date = (end_day - 27).iso8601
end_date = end_day.iso8601

request =
  Google::Apis::SearchconsoleV1::SearchAnalyticsQueryRequest.new(
    start_date: start_date,
    end_date: end_date,
    dimensions: %w[query page],
    row_limit: 25000,
    data_state: "final"
  )

response =
  service.query_searchanalytic(
    SITE_URL,
    request
  )

rows = response.rows || []

query_summary = SearchConsoleQueryTotals.call(rows)

CSV.open(query_pages_csv, "w") do |csv|
  csv << [
    "query",
    "page",
    "clicks",
    "impressions",
    "ctr",
    "position"
  ]

  rows.each do |row|
    query = row.keys[0]
    page = row.keys[1]

    csv << [
      query,
      page,
      row.clicks,
      row.impressions,
      row.ctr,
      row.position
    ]
  end
end

CSV.open(queries_csv, "w") do |csv|
  csv << [
    "query",
    "clicks",
    "impressions",
    "ctr",
    "position"
  ]

  query_summary.each do |query, summary|
    csv << [
      query,
      summary[:clicks],
      summary[:impressions],
      summary[:ctr]&.round(4),
      summary[:position]&.round(2)
    ]
  end
end

output_dir.join("gsc_metadata.json").write(JSON.pretty_generate(
  property: SITE_URL, start_date: start_date, end_date: end_date, timezone: "America/Los_Angeles",
  dimensions: %w[query page], data_state: "final", exported_at: Time.current.utc.iso8601,
  rows: rows.size, row_limit: 25000, row_limit_reached: rows.size >= 25000,
  coverage_note: "APIの匿名化・取得上限により、検索実績の全件を保証しません。",
  ctr_calculation: "sum_clicks / sum_impressions", position_calculation: "impression_weighted"))

puts "Saved:"
puts queries_csv
puts query_pages_csv
