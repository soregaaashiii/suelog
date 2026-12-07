class EnableDefaultArticleSidebarAds < ActiveRecord::Migration[7.1]
  def up
    ad = AffiliateAd.find_by(key: ProductAds::ArticleDefault::KEY) || ProductAds::ArticleDefault.install!
    ad.update!(placements: (ad.placements + ["sidebar"]).uniq)
  end

  def down
    ad = AffiliateAd.find_by(key: ProductAds::ArticleDefault::KEY)
    ad&.update!(placements: ad.placements - ["sidebar"])
  end
end
