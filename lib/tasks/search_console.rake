namespace :search_console do
  desc "GSC日別取得を再開可能な小単位で進める（設定と認証が必要）"
  task sync: :environment do
    raise "GSC API settings missing: #{SearchConsoleApi::Config.missing.join(', ')}" unless SearchConsoleApi::Config.ready?
    batches = Integer(ENV.fetch("BATCHES", "1"))
    raise "BATCHES must be 1..20" unless batches.between?(1,20)
    SearchConsoleSyncRun.enqueue_days(property: SearchConsoleApi::Config.property, search_type: SearchConsoleApi::Config.search_type)
    worker = SearchConsoleApi::Worker.new
    batches.times do
      break if worker.perform == :idle
      sleep 2 if batches > 1
    end
    SearchConsoleApi::Rollup.enqueue(property: SearchConsoleApi::Config.property, search_type: SearchConsoleApi::Config.search_type)
  end
end
