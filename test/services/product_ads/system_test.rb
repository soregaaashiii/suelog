require "test_helper"
require "ostruct"
class ProductAdsSystemTest < ActiveSupport::TestCase
  setup do
    @env = ENV.to_h.slice("PRODUCT_ADS_ENABLED", "LINKSHARE_MERCHANT_ID", "LINKSHARE_SIGNATURE_ENABLED")
    ENV["PRODUCT_ADS_ENABLED"] = "true"
    ENV["LINKSHARE_MERCHANT_ID"] = "123"
    ENV.delete("LINKSHARE_SIGNATURE_ENABLED")
    @ad = AffiliateAd.create!(key: "product-test-#{SecureRandom.hex(4)}", ad_type: "rakuten_auto", active: true, placements: ["footer"])
    @products = 6.times.map do |i|
      product = AdProduct.create!(external_id: "sku#{i}", sku: "sku#{i}", merchant_id: "123", name: "商品#{i}", affiliate_url: "https://click.linksynergy.com/fs-bin/click?id=publisher&mid=123&offerid=42.1", image_url: "https://example.com/image.png", available: true, expires_at: 1.hour.from_now, price: 1000, currency: "JPY")
      @ad.ad_candidates.create!(ad_product: product)
      product
    end
    @request = OpenStruct.new(remote_ip: "192.0.2.1", user_agent: "Mozilla/5.0 test-browser")
    @cookies = OpenStruct.new(signed: {})
    @context = { "page_type" => "article", "page_key" => "/articles/test", "category" => "未分類", "placement" => "footer" }
  end
  teardown do
    %w[PRODUCT_ADS_ENABLED LINKSHARE_MERCHANT_ID LINKSHARE_SIGNATURE_ENABLED].each { |key| @env.key?(key) ? ENV[key] = @env[key] : ENV.delete(key) }
  end
  def serve = ProductAds::Delivery.new(@context, @request, @cookies).serve
  def event(result, kind, request: @request, cookies: @cookies)
    ProductAds::Events.record(token: result[:token], kind: kind, request: request, cookies: cookies, trusted_click: kind == "click")
  end
  test "feature flag, stale stock and paused candidates cannot deliver" do
    ENV.delete("PRODUCT_ADS_ENABLED")
    assert_nil serve
    ENV["PRODUCT_ADS_ENABLED"] = "true"
    @ad.ad_candidates.first.update!(control: "paused")
    assert_not_includes @ad.ad_candidates.enabled, @ad.ad_candidates.first
    AdProduct.where(id: @products.map(&:id)).update_all(expires_at: 1.minute.ago)
    assert_nil serve
  end
  test "initial weights equal and hierarchy falls back to global evidence" do
    optimizer = ProductAds::Optimizer.new(@ad)
    weights = optimizer.delivery_weights(@ad.ad_candidates.to_a)
    assert_equal 6, weights.size
    assert_in_delta 1, weights.values.sum
    assert_equal 1, weights.values.uniq.size
    AdDailyMetric.create!(affiliate_ad: @ad, ad_product_id: @products.first.id, day: Date.current, level: "site", context_key: "all", placement: "manual", device: "desktop", impressions: 100, clicks: 20)
    ranked = optimizer.rankings(@ad.ad_candidates.to_a, nodes: [["site", "all"], ["page", "/new"]], placement: "footer", device: "mobile")
    assert_equal @products.first.id, ranked.first[:candidate].ad_product_id
    assert_operator ranked.first[:ctr], :>, 0.02
    optimizer.optimize!
    assert_equal 0, @ad.ad_candidates.where(state: "stopped").count
  end
  test "events deduplicate, enforce view timing and record each hierarchy once" do
    result = serve
    assert result
    assert event(result, "display")
    assert_not event(result, "display")
    assert_not event(result, "view")
    travel 2.seconds do
      assert event(result, "view")
      assert event(result, "click")
      assert_not event(result, "click")
    end
    assert_equal 4, AdDailyMetric.where(affiliate_ad: @ad).count
    assert_equal [1], AdDailyMetric.where(affiliate_ad: @ad).pluck(:impressions).uniq
    assert_equal [1], AdDailyMetric.where(affiliate_ad: @ad).pluck(:viewed).uniq
    assert_equal [1], AdDailyMetric.where(affiliate_ad: @ad).pluck(:clicks).uniq
  end
  test "excluded traffic and stolen event tokens never count" do
    result = serve
    assert_not event(result, "display", request: OpenStruct.new(remote_ip: "192.0.2.2", user_agent: @request.user_agent))
    assert_not event(result, "display", cookies: OpenStruct.new(signed: { exclude_product_ad_events: "1" }))
    assert_not event(result, "display", request: OpenStruct.new(remote_ip: @request.remote_ip, user_agent: "Googlebot"))
    assert_equal 0, AdDailyMetric.where(affiliate_ad: @ad).count
  end
  test "signature is opt in and preserves existing encoded URL bytes" do
    url = @products.first.affiliate_url + "&murl=https%3A%2F%2Fexample.com%2F%3Fa%3D1%26b%3D2"
    assert_equal url, ProductAds::Links.with_signature(url, "abc123")
    ENV["LINKSHARE_SIGNATURE_ENABLED"] = "true"
    assert_equal url + "&u1=abc123", ProductAds::Links.with_signature(url, "abc123")
    assert_not ProductAds::Links.valid?("https://evil.example/fs-bin/click?id=x&mid=123", merchant_id: "123")
  end
  test "conversion import is atomic idempotent and does not invent page attribution" do
    result = serve
    assert event(result, "click")
    header = "external_id,order_id,merchant_id,sku,u1,status,currency,commission,quantity,occurred_at\n"
    row = "event1,order1,123,sku0,#{result[:exposure].uid},pending,JPY,100,1,2026-11-29T10:00:00+09:00\n"
    assert_equal 1, ProductAds::ConversionImport.call(header + row)
    ProductAds::ConversionImport.call(header + row.sub("pending", "confirmed"))
    assert_equal 1, AdConversion.where(external_id: "event1").count
    conversion = AdConversion.find_by!(external_id: "event1")
    assert_equal "confirmed", conversion.status
    assert_equal result[:product].id, conversion.ad_product_id
    assert_equal @context["page_key"], conversion.page_key
    ProductAds::ConversionImport.call(header + "event2,order2,123,sku0,,pending,JPY,0,1,2026-11-29T10:00:00+09:00\n")
    assert_nil AdConversion.find_by!(external_id: "event2").affiliate_ad_id
    assert_raises(ProductAds::ConversionImport::Error) { ProductAds::ConversionImport.call(header + row.sub("event1", "event3").sub("JPY", "USD")) }
    assert_not AdConversion.exists?(external_id: "event3")
  end
  test "exploration shares remain normalized and manual optimization off freezes weights" do
    candidates = @ad.ad_candidates.order(:id).to_a
    candidates.each_with_index { |candidate, index| candidate.update!(state: %w[winner collecting new][index % 3]) }
    weights = ProductAds::Optimizer.new(@ad).delivery_weights(candidates)
    assert_in_delta 1, weights.values.sum
    assert_in_delta 0.6, weights.sum { |candidate, weight| candidate.state == "winner" ? weight : 0 }
    assert_in_delta 0.2, weights.sum { |candidate, weight| candidate.state == "new" ? weight : 0 }
    @ad.update!(optimization_enabled: false)
    candidates.each { |candidate| candidate.update!(delivery_weight: 0) }
    candidates.first.update!(delivery_weight: 1)
    5.times { assert_equal candidates.first.ad_product_id, serve[:product].id }
  end
  test "maintenance records missing API setup and serializes updates across advertisements" do
    previous_token = ENV.delete("LINKSHARE_API_TOKEN")
    run = ProductAds::Maintenance.call(@ad)
    assert_equal "completed", run.state
    assert_includes run.details.fetch("catalog"), "API未設定"
    running = @ad.ad_optimization_runs.create!(trigger: "test")
    skipped = ProductAds::Maintenance.call(@ad)
    assert_equal "skipped", skipped.state
    assert running.reload.finished_at.nil?
  ensure
    previous_token.nil? ? ENV.delete("LINKSHARE_API_TOKEN") : ENV["LINKSHARE_API_TOKEN"] = previous_token
  end
  test "bad settings and forbidden placements rejected; deleting ad keeps conversion ledger" do
    @ad.optimization_settings = { "ctr_weight" => -10, "cvr_weight" => 100, "rpm_weight" => 10 }
    assert_not @ad.valid?
    @ad.optimization_settings = {}
    @ad.placements = ["", "footer"]
    assert @ad.save
    result = serve
    event(result, "click")
    @ad.destroy!
    assert_not AdExposure.exists?(affiliate_ad_id: @ad.id)
  end
end
