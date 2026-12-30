namespace :search_masters do
  desc "初回だけ検索マスタを構築。既存店舗の全件再分類は明示指定時のみ"
  task prepare: :environment do
    tasks = SearchMasterPreparation.required(force: ENV["REFRESH_SEARCH_MASTERS"] == "1")
    puts "Search masters already prepared; skipping full reclassification" if tasks.empty?
    tasks.each { |name| Rake::Task[name].invoke }
  end
end
