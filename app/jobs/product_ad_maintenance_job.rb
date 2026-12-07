class ProductAdMaintenanceJob < ApplicationJob
  def perform(ad_id)
    ad = AffiliateAd.where(ad_type: %w[rakuten_auto yahoo_auto ec_auto]).find_by(id: ad_id)
    ProductAds::Maintenance.call(ad, trigger: "manual") if ad
  end
end
