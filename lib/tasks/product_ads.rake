namespace :product_ads do
  desc "Refresh shared products and optimize active automated ads (external cron required)"
  task maintain: :environment do
    begin
      ProductAds::Maintenance.import_report!
    rescue ProductAds::Http::Error, ProductAds::ConversionImport::Error, JSON::ParserError
      warn "成果レポートを取得できませんでした。設定と権限を確認してください。商品更新は続行します"
    end
    AffiliateAd.active.where(ad_type: "rakuten_auto").find_each { |ad| ProductAds::Maintenance.call(ad) }
  end
  desc "Import the official account-generated report URL using explicit column mapping"
  task import_report: :environment do
    puts "Imported #{ProductAds::Maintenance.import_report!} conversion events"
  end
end
