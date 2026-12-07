namespace :product_ads do
  desc "Refresh shared EC products and optimize active automated ads"
  task maintain: :environment do
    ProductAds::ScheduledMaintenance.call(force: true)
  end
  desc "Import the official account-generated report URL using explicit column mapping"
  task import_report: :environment do
    puts "Imported #{ProductAds::Maintenance.import_report! + ProductAds::ValueCommerceReport.call} conversion events"
  end
end
