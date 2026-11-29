namespace :areas do
  desc "既存データを保持して全国エリアマスタと店舗所属を更新（外部APIなし）"
  task refresh: :environment do
    Areas::Bootstrap.call
    Areas::Indexer.refresh!
    puts "area nodes=#{AreaNode.count}, memberships=#{ShopAreaMembership.count}"
  end
end
