require "test_helper"

class SearchConsoleApiRollupTest < ActiveSupport::TestCase
  test "56 completed days produce comparable weighted periods without external calls or duplicate runs" do
    finish = SearchConsoleApi::Config.available_date
    SearchConsoleSyncRun.enqueue_days(property: "sc-domain:suelog.jp", finish: finish, days: 56)
    SearchConsoleSyncRun.order(:id).each do |run|
      current = run.data_date >= finish-27
      report = SearchConsoleImport.create!(period_start: run.data_date, period_end: run.data_date,
        current_filename: "API", search_context: "web", source_kind: "api_daily")
      values = {period:0,path:"/areas/suita",clicks:current ? 1 : 2,impressions:10,position:current ? 4 : 8}
      report.page_metrics.create!(values)
      report.query_metrics.create!(values.merge(query:"江坂 カフェ",row_key:Digest::SHA256.hexdigest(["/areas/suita","江坂 カフェ"].to_json)))
      run.update!(state:"completed",search_console_import:report)
    end
    run = SearchConsoleApi::Rollup.enqueue(property:"sc-domain:suelog.jp",search_type:"web",finish:finish)
    assert_no_difference "SearchConsoleSyncRun.count" do
      assert_equal run.id, SearchConsoleApi::Rollup.enqueue(property:"sc-domain:suelog.jp",search_type:"web",finish:finish).id
    end
    client = Object.new
    client.define_singleton_method(:query) { |**| raise "rollups must not call an external API" }
    worker = SearchConsoleApi::Worker.new(client: client)
    worker.define_singleton_method(:fail_batch) { |_payload, error, _now| raise error }
    4.times { assert_equal :processed, worker.perform }
    assert_equal "completed", run.reload.state
    report = run.search_console_import
    assert report.comparison?
    assert_equal 28, report.page_metrics.period_current.sole.clicks
    assert_equal 56, report.page_metrics.period_previous.sole.clicks
    assert_equal BigDecimal("4"), report.page_metrics.period_current.sole.position
    assert_equal BigDecimal("8"), report.page_metrics.period_previous.sole.position
    assert_equal 28, report.query_metrics.period_current.sole.clicks
    assert_equal [report.id], SearchConsoleImport.visible_reports.pluck(:id)
    row = SearchConsolePerformance.new(report).apply([{path:"/areas/suita",status:"index"}]).sole
    assert_includes row.dig(:performance,:candidates), "click_decline"
    assert_equal(-28,row.dig(:performance,:deltas,:clicks))
  end

  test "missing days do not manufacture a complete comparison" do
    assert_nil SearchConsoleApi::Rollup.enqueue(property:"sc-domain:suelog.jp",search_type:"web")
  end

  test "rollup cursor resumes 500 groups at a time and never adds duplicate totals" do
    report = SearchConsoleImport.create!(period_start: Date.current-3,period_end: Date.current-3,current_filename:"API",search_context:"web",source_kind:"api_daily")
    now = Time.current
    report.page_metrics.insert_all!(501.times.map { |i| {period:0,path:"/shops/#{10000+i}",clicks:1,impressions:10,position:2,created_at:now,updated_at:now} })
    run = SearchConsoleSyncRun.create!(sync_key:"a"*64,property:"sc-domain:suelog.jp",data_date:Date.current-3,kind:"rollup",phase:"current_pages",
      configuration:{"current_ids"=>[report.id],"previous_ids"=>[]})
    client = Object.new
    client.define_singleton_method(:query) { |**| raise "no API calls" }
    worker = SearchConsoleApi::Worker.new(client:client)
    worker.define_singleton_method(:fail_batch) { |_payload,error,_now| raise error }
    assert_equal :processed,worker.perform
    assert_equal "current_pages",run.reload.phase
    assert_equal 500,run.search_console_import.page_metrics.count
    assert run.cursor.present?
    assert_equal :processed,SearchConsoleApi::Worker.new(client:client).perform
    assert_equal "previous_pages",run.reload.phase
    assert_equal 501,run.search_console_import.page_metrics.count
    3.times { worker.perform }
    assert_equal "completed",run.reload.state
    assert_equal 501,run.search_console_import.page_metrics.sum(:clicks)
  end
end
