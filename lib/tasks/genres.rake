namespace :genres do
  desc "全登録ジャンルを抽出し、移行計画をJSON出力（書き込みなし）"
  task dry_run: :environment do
    puts JSON.pretty_generate(Genres::Inventory.report)
  end
  desc "元情報を保持してジャンル分類と所属を更新（再実行可能）"
  task refresh: :environment do
    puts "Genre migration plan: #{Genres::Inventory.report.slice(:original_genre_count, :classified_count, :classification_rate).to_json}"
    Genres::Bootstrap.call
    Genres::Indexer.refresh!
    report = Genres::Indexer.audit
    puts JSON.pretty_generate(report)
    raise "ジャンル分類漏れを検出しました" if report[:missing].any? || report[:missing_shop_ids].any?
  end
end
