module ProductAds
  # A normal, editable ad in the existing manager; never provision during a view.
  class ArticleDefault
    KEY = "article_default_ec".freeze

    def self.install!
      AffiliateAd.transaction do
        existing = AffiliateAd.find_by(key: KEY)
        return existing if existing
        ad = AffiliateAd.create!(key: KEY, ad_type: "ec_auto", active: true,
          placements: ["footer", "sidebar"], page_types: ["article", "map"], devices: %w[desktop mobile],
          optimization_enabled: true, frequency: 100, advertiser_name: "記事標準・EC自動最適化",
          optimization_settings: {
            "providers" => %w[linkshare yahoo], "revenue_first" => true,
            "searches" => ["携帯灰皿", "ライター", "シガレットケース", "タバコ 消臭", "空気清浄機"].map { |word| { "keyword" => word, "category" => word } },
            "excluded_keywords" => %w[猫砂 ネコ砂 ねこ砂 ペットシーツ デオシート 紙おむつ オムツ 介護用品]
          })
        # Reuse shared, approved stock instead of waiting for an external refresh.
        AdCandidate.enabled.joins(:affiliate_ad, :ad_product)
          .where(affiliate_ads: { active: true, ad_type: %w[rakuten_auto yahoo_auto ec_auto] })
          .where.not(affiliate_ad_id: ad.id).merge(AdProduct.deliverable).includes(:ad_product).find_each do |source|
          product = source.ad_product
          next unless Providers.allowed?(product, ad) && Providers.valid_link?(product)
          ad.ad_candidates.find_or_create_by!(ad_product: product)
        end
        Optimizer.new(ad).optimize! if ad.ad_candidates.exists?
        ad
      end
    end
  end
end
