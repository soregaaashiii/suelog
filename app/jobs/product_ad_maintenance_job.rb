class ProductAdMaintenanceJob < ApplicationJob
  def perform(ad_id)
    ad = AffiliateAd.find_by(id: ad_id, ad_type: "rakuten_auto")
    ProductAds::Maintenance.call(ad, trigger: "manual") if ad
  end
end
