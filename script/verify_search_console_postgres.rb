# Disposable local PostgreSQL only; never calls Google or changes production.
raise "test environment required" unless Rails.env.test?
socket = ENV.fetch("SUELOG_GSC_TEST_SOCKET")
raise "disposable socket required" unless socket.start_with?("/tmp/suelog-open-ids-")
begin
ActiveRecord::Base.establish_connection(adapter:"postgresql",host:socket,port:55439,
  database:"suelog_gsc_sync_test",username:"suelog_test",pool:4)
require Rails.root.join("db/migrate/20261125000100_create_search_console_imports")
require Rails.root.join("db/migrate/20261230010000_create_search_console_query_metrics")
require Rails.root.join("db/migrate/20270101020000_add_resumable_search_console_sync")
require Rails.root.join("db/migrate/20261125000200_create_seo_page_settings")
require Rails.root.join("db/migrate/20270101020100_add_reviewed_seo_publication_policy")
connection = ActiveRecord::Base.connection
[CreateSearchConsoleImports,CreateSearchConsoleQueryMetrics,AddResumableSearchConsoleSync,CreateSeoPageSettings,AddReviewedSeoPublicationPolicy].each { |migration| migration.new.exec_migration(connection,:up) }
SearchConsoleSyncRun.enqueue_days(property:"sc-domain:suelog.jp",days:1)
run = SearchConsoleSyncRun.last
ready,release = Queue.new,Queue.new
catalog = Object.new
catalog.define_singleton_method(:eligible_paths) { |paths| paths.to_set }
first_client = Object.new
first_client.define_singleton_method(:query) do |**|
  held = ActiveRecord::Base.connection_pool.connections.any? { |conn| conn.in_use? && conn.owner == Thread.current }
  raise "connection held across external request" if held
  ready << true
  release.pop
  [{keys:["https://suelog.jp/"],clicks:1,impressions:10,position:2.0}]
end
publisher = Thread.new { SearchConsoleApi::Worker.new(client:first_client,catalog:catalog).perform }
Timeout.timeout(5) { ready.pop }
no_calls = Object.new
no_calls.define_singleton_method(:query) { |**| raise "active lease allowed another API call" }
raise "active lease not respected" unless Timeout.timeout(2) { SearchConsoleApi::Worker.new(client:no_calls,catalog:catalog).perform } == :idle
empty = Object.new
empty.define_singleton_method(:query) { |**| [] }
future = Time.current+3.minutes
SearchConsoleApi::Worker.new(client:empty,catalog:catalog).perform(now:future)
release << true
raise "late lease wrote data" unless publisher.value == :superseded
raise "late data persisted" unless run.reload.search_console_import.page_metrics.count.zero?
SearchConsoleApi::Worker.new(client:empty,catalog:catalog).perform
raise "daily phase incomplete" unless run.reload.state == "completed"
report = run.search_console_import
now = Time.current
report.page_metrics.insert_all!(501.times.map { |i| {period:0,path:"/shops/#{10000+i}",clicks:1,impressions:10,position:2.5,created_at:now,updated_at:now} })
query = "検"*2000
key = Digest::SHA256.hexdigest(["/",query].to_json)
report.query_metrics.create!(period:0,path:"/",query:query,row_key:key,clicks:1,impressions:10,position:2.5)
report.query_metrics.upsert_all([{period:0,path:"/",query:query,row_key:key,clicks:2,impressions:10,position:2.5,created_at:now,updated_at:now}],unique_by: :idx_gsc_query_api_identity)
raise "Unicode query duplicate" unless report.query_metrics.count == 1 && report.query_metrics.first.clicks == 2
rollup = SearchConsoleSyncRun.create!(sync_key:"b"*64,property:"sc-domain:suelog.jp",data_date:run.data_date,kind:"rollup",phase:"current_pages",
  configuration:{"current_ids"=>[report.id],"previous_ids"=>[report.id]})
worker = SearchConsoleApi::Worker.new(client:no_calls,catalog:catalog)
worker.define_singleton_method(:fail_batch) { |_payload,error,_now| raise error }
8.times { worker.perform }
raise "rollup not complete" unless rollup.reload.state == "completed"
result = rollup.search_console_import
raise "page sum mismatch" unless result.page_metrics.period_current.sum(:clicks) == 501
raise "weighted position mismatch" unless result.page_metrics.period_previous.first.position == BigDecimal("2.5")
raise "query sum mismatch" unless result.query_metrics.period_current.first.clicks == 2
review = { "minimum_shops" => "5", "approved" => "1", "demand_evidence" => "確認した検索需要の根拠", "intent_evidence" => "確認した検索意図の根拠" }
setting = SeoPageSetting.new(path:"/areas/test-only", publication_review:review)
setting.save!(validate:false) # No real SEO master tables in this disposable database.
restored = SeoPageSetting.where.not(publication_review:nil).pluck(:publication_review).sole
raise "publication JSON changed" unless restored == review
puts "PostgreSQL verification passed: active/stale leases, no network-held DB connection, Unicode identity, 500-group cursors, exact totals, weighted positions and publication review JSON. No external API called."
ensure
  release << true if defined?(release)
  publisher&.join(2) if defined?(publisher)
  ActiveRecord::Base.connection_pool.disconnect!
end
