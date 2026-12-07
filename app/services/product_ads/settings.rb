module ProductAds
  class Settings
    DEFAULTS = {
      "providers" => %w[linkshare yahoo], "refresh_hours" => 6, "display_count" => 1,
      "price_min" => nil, "price_max" => nil, "excluded_keywords" => [], "excluded_products" => [],
      "searches" => ["携帯灰皿", "ライター", "シガレットケース", "消臭用品", "空気清浄機"].map { |s| { "keyword" => s, "category" => s, "genre_id" => nil } },
      "pool_size" => 10, "min_impressions" => 200, "min_viewed" => 50,
      "prior_strength" => 100, "winner_share" => 60, "collecting_share" => 20, "new_share" => 20,
      "ctr_weight" => 80, "cvr_weight" => 10, "rpm_weight" => 10,
      "revenue_conversions" => 30, "mature_conversions" => 100, "stop_ratio" => 0.5
    }.freeze
    def self.for(ad) = DEFAULTS.merge((ad.optimization_settings.is_a?(Hash) ? ad.optimization_settings : {}))
    def self.enabled? = ENV["PRODUCT_ADS_ENABLED"] == "true"
    def self.signature? = ENV["LINKSHARE_SIGNATURE_ENABLED"] == "true"
    def self.api_ready? = ENV["LINKSHARE_API_TOKEN"].present? && ENV["LINKSHARE_MERCHANT_ID"].present?
  end
end
