module ProductAdsHelper
  def article_product_ad_slot
    body = @article_body_source || @article.body.to_s
    # An explicit ad (including a sidebar ad) owns its placement.
    return "" if body.match?(ArticlesHelper::AD_KEY_SHORTCODE_REGEX) || body.match?(ArticlesHelper::AD_LINK_SHORTCODE_REGEX) || body.match?(/\[sidebar_ad\]/i)
    product_ad_slot(key: ProductAds::ArticleDefault::KEY)
  end

  def product_ad_slot(placement: "footer", key: nil)
    return "" unless ProductAds::Settings.enabled?
    ads = AffiliateAd.active
    ads = ads.where(key: key) if key
    return "" unless ads.pluck(:placements).any? { |placements| placements.include?(placement) }
    token = ProductAds::Context.token(ProductAds::Context.build(self, placement: placement, key: key))
    tag.div(tag.span("", aria: { hidden: true }), data: { controller: "product-ad", product_ad_context_value: token }, hidden: true)
  end
end
