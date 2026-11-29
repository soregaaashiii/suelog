namespace :areas do
  desc "駅名の補正・重複統合予定を表示（書き込みなし）"
  task station_audit: :environment do
    puts JSON.pretty_generate(Areas::StationCleanup.call(dry_run: true))
  end

  desc "既存データを保持して全国エリアマスタと店舗所属を更新（外部APIなし）"
  task refresh: :environment do
    Areas::Bootstrap.call
    Areas::StationCleanup.call
    Areas::Indexer.refresh!
    puts "area nodes=#{AreaNode.count}, memberships=#{ShopAreaMembership.count}"
  end
end
