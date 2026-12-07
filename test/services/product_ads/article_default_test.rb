require "test_helper"
require "ostruct"

class ProductAdsArticleDefaultTest < ActiveSupport::TestCase
  setup do
    @keys = %w[PRODUCT_ADS_ENABLED VALUECOMMERCE_SID VALUECOMMERCE_PID LINKSHARE_MERCHANT_ID]
    @saved = ENV.to_h.slice(*@keys)
    ENV.update("PRODUCT_ADS_ENABLED" => "true", "VALUECOMMERCE_SID" => "123", "VALUECOMMERCE_PID" => "456", "LINKSHARE_MERCHANT_ID" => "999")
    @ad = AffiliateAd.create!(key: "revenue-test", ad_type: "ec_auto", optimization_settings: { "revenue_first" => true })
    @rakuten = candidate("linkshare")
    @yahoo = candidate("yahoo")
  end
  teardown { @keys.each { |key| @saved.key?(key) ? ENV[key] = @saved[key] : ENV.delete(key) } }

  def candidate(provider, suffix = "")
    url = provider == "yahoo" ? "https://ck.jp.ap.valuecommerce.com/servlet/referral?sid=123&pid=456&vc_url=https%3A%2F%2Fstore.shopping.yahoo.co.jp%2Fshop%2Fitem.html" : "https://click.linksynergy.com/fs-bin/click?id=publisher&mid=999"
    product = AdProduct.create!(provider: provider, external_id: "#{provider}#{suffix}", merchant_id: provider == "yahoo" ? "456" : "999", name: "携帯灰皿", image_url: "https://example.com/image.jpg", affiliate_url: url, available: true, expires_at: 1.hour.from_now)
    @ad.ad_candidates.create!(ad_product: product, state: "winner")
  end

  def evidence(candidate, commission:, clicks: 100)
    product = candidate.ad_product
    AdDailyMetric.create!(affiliate_ad: @ad, ad_product_id: product.id, day: Date.current, level: "site", context_key: "all", placement: "footer", device: "desktop", impressions: 1000, viewed: 500, clicks: clicks)
    30.times do |i|
      AdConversion.create!(affiliate_ad: @ad, ad_product: product, provider: product.provider, external_id: "#{product.id}-#{i}", merchant_id: product.merchant_id, order_id: "#{product.id}-#{i}", attribution: "product_only", commission: commission, currency: "JPY", occurred_at: Time.current, status: "confirmed")
    end
  end

  test "higher revenue wins across providers even with lower CTR and fresh products keep test weight" do
    evidence(@rakuten, commission: 100, clicks: 50)
    evidence(@yahoo, commission: 10, clicks: 200)
    optimizer = ProductAds::Optimizer.new(@ad)
    ranked = optimizer.rankings([@rakuten, @yahoo])
    assert_equal @rakuten, ranked.first[:candidate]
    assert ranked.first[:revenue_first]
    AdConversion.where(ad_product_id: @yahoo.ad_product_id).update_all(commission: 200)
    ranked = ProductAds::Optimizer.new(@ad).rankings([@rakuten, @yahoo])
    assert_equal @yahoo, ranked.first[:candidate]
    fresh = candidate("yahoo", "fresh")
    fresh.update!(state: "new")
    weights = ProductAds::Optimizer.new(@ad).delivery_weights([@rakuten, @yahoo, fresh])
    assert_operator weights[fresh], :>, 0
    assert_operator weights[@yahoo], :>, weights[@rakuten]
    assert_in_delta 1, weights.values.sum
  end

  test "equal comparable revenue prefers Yahoo and unobserved sales remain CTR evidence" do
    evidence(@rakuten, commission: 100)
    evidence(@yahoo, commission: 100)
    optimizer = ProductAds::Optimizer.new(@ad)
    assert_equal @yahoo, optimizer.rankings([@rakuten, @yahoo]).first[:candidate]
    weights = optimizer.delivery_weights([@rakuten, @yahoo])
    assert_operator weights[@yahoo], :>, weights[@rakuten]
    @rakuten.update!(state: "new")
    @yahoo.update!(state: "new")
    weights = optimizer.delivery_weights([@rakuten, @yahoo])
    assert_operator weights[@yahoo], :>, weights[@rakuten]
    assert_operator weights[@rakuten], :>, 0
    AdConversion.where(ad_product_id: @yahoo.ad_product_id).delete_all
    rows = ProductAds::Optimizer.new(@ad).rankings([@rakuten, @yahoo])
    assert rows.none? { |row| row[:revenue_first] }
    assert_in_delta rows.first[:score], rows.last[:score]
  end

  test "installer reuses approved products idempotently without overwriting administrator changes" do
    AffiliateAd.where(key: ProductAds::ArticleDefault::KEY).destroy_all
    @yahoo.update!(control: "paused")
    ad = ProductAds::ArticleDefault.install!
    assert_equal "ec_auto", ad.ad_type
    assert_equal ["article"], ad.page_types
    assert_equal [@rakuten.ad_product_id], ad.ad_candidates.pluck(:ad_product_id)
    ad.update!(active: false)
    assert_equal ad.id, ProductAds::ArticleDefault.install!.id
    assert_not ad.reload.active?
  end
end
