class EnableMapFooterEcAds < ActiveRecord::Migration[8.0]
  def up
    ad = AffiliateAd.find_by(key: ProductAds::ArticleDefault::KEY) || ProductAds::ArticleDefault.install!
    ad.update!(page_types: (ad.page_types + ["map"]).uniq)
  end

  def down
    ad = AffiliateAd.find_by(key: ProductAds::ArticleDefault::KEY)
    ad&.update!(page_types: ad.page_types - ["map"])
  end
end
