module ProductAdsHelper
  def product_ad_slot(placement: "footer", key: nil)
    return "" unless ProductAds::Settings.enabled?
    ads = AffiliateAd.active
    ads = ads.where(key: key) if key
    return "" unless ads.pluck(:placements).any? { |placements| placements.include?(placement) }
    token = ProductAds::Context.token(ProductAds::Context.build(self, placement: placement, key: key))
    tag.div(tag.span("", aria: { hidden: true }), data: { controller: "product-ad", product_ad_context_value: token }, hidden: true)
  end
end
