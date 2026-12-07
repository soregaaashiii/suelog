require "test_helper"
require "ostruct"
require_relative "../../support/product_ad_http_stub"
class ProductAdsYahooTest < ActiveSupport::TestCase
  include ProductAdHttpStub
  setup do
    @keys = %w[PRODUCT_ADS_ENABLED YAHOO_SHOPPING_APP_ID VALUECOMMERCE_SID VALUECOMMERCE_PID LINKSHARE_API_TOKEN LINKSHARE_MERCHANT_ID LINKSHARE_SIGNATURE_ENABLED VALUECOMMERCE_REPORT_CLIENT_KEY VALUECOMMERCE_REPORT_CLIENT_SECRET VALUECOMMERCE_REPORT_MERCHANT_ID]
    @saved = ENV.to_h.slice(*@keys)
    @keys.each { |key| ENV.delete(key) }
    ENV.update("PRODUCT_ADS_ENABLED" => "true", "YAHOO_SHOPPING_APP_ID" => "test-app", "VALUECOMMERCE_SID" => "123", "VALUECOMMERCE_PID" => "456")
    Rails.cache.clear
    @ad = AffiliateAd.create!(key: "yahoo-test", ad_type: "yahoo_auto", active: true)
    @url = "https://ck.jp.ap.valuecommerce.com/servlet/referral?sid=123&pid=456&vc_url=https%3A%2F%2Fstore.shopping.yahoo.co.jp%2Fshop%2Fitem.html"
    @item = { "code" => "shop_item", "name" => "携帯灰皿", "description" => "持ち運び用", "url" => @url, "price" => 1200, "inStock" => true, "image" => { "medium" => "https://item-shopping.c.yimg.jp/product.jpg" }, "affiliateRate" => 2, "review" => { "rate" => 4.3, "count" => 12 } }
  end
  teardown { @keys.each { |key| @saved.key?(key) ? ENV[key] = @saved[key] : ENV.delete(key) }; Rails.cache.clear }
  def catalog(item = @item)
    with_product_http(JSON.generate("hits" => [item])) { ProductAds::YahooCatalog.new(@ad).refresh }
    @ad.ad_products.first
  end
  test "Yahoo alone fetches documented facts and exact official affiliate URL" do
    product = catalog
    assert_equal "yahoo", product.provider
    assert_equal @url, product.affiliate_url
    assert_equal "https://store.shopping.yahoo.co.jp/shop/item.html", product.item_url
    assert_equal "持ち運び用", product.description
    assert_equal 1200, product.price
    assert product.available?
    assert_equal 4.3, product.review_rating.to_f
    assert_nil product.popularity_rank
    assert_equal 2, product.commission_rate
    assert_in_delta 6.hours.from_now.to_i, product.expires_at.to_i, 2
    assert ProductAds::Providers.ready?("yahoo")
    assert_not ProductAds::Providers.ready?("linkshare")
    ENV["LINKSHARE_SIGNATURE_ENABLED"] = "true"
    assert_equal @url, product.click_url("abc123")
  end
  test "exact product lookup updates real stock and price without guessed availability" do
    product = catalog
    xml = '<ResultSet xmlns="urn:yahoo:jp:itemLookup"><Result><Hit><Code>shop_item</Code><Name>灰皿</Name><Url>' + CGI.escapeHTML(@url) + '</Url><Price currency="JPY">1500</Price><Availability>outofstock</Availability><Image><Medium>https://item-shopping.c.yimg.jp/product.jpg</Medium></Image></Hit></Result></ResultSet>'
    with_product_http(->(url, **options) { assert_includes url, "itemLookup"; assert_equal "shop_item", options[:params][:itemcode]; xml }) do
      assert_equal 1, ProductAds::YahooCatalog.new(@ad).refresh_product(product)
    end
    assert_equal false, product.reload.available
    assert_equal 1500, product.price
    assert_not_includes AdProduct.deliverable, product
  end
  test "direct, wrong-site, duplicate tracking params and wrong account URLs are rejected" do
    urls = ["https://store.shopping.yahoo.co.jp/shop/item.html", @url.sub("pid=456", "pid=999"), @url + "&pid=999", @url.sub("store.shopping.yahoo.co.jp", "evil.example")]
    urls.each { |url| assert_not ProductAds::Providers.yahoo_link?(url, merchant_id: "456") }
    with_product_http(JSON.generate("hits" => [@item.merge("url" => urls.first)])) { assert_equal 0, ProductAds::YahooCatalog.new(@ad).refresh }
    assert_empty @ad.ad_products
  end
  test "unknown inventory and expired products cannot deliver and API failure preserves cached product" do
    product = catalog(@item.except("inStock", "affiliateRate", "review"))
    assert_nil product.available
    assert_nil product.review_count
    assert_nil product.commission_rate
    assert_not_includes AdProduct.deliverable, product
    product.update!(available: true)
    with_product_http(->(*) { raise ProductAds::Http::Error, "mock outage" }) do
      run = ProductAds::Maintenance.call(@ad)
      assert_equal "partial", run.state
    end
    assert_equal @url, product.reload.affiliate_url
    assert product.available?
    product.update!(expires_at: 1.minute.ago)
    assert_not_includes AdProduct.deliverable, product
  end
  test "price and keyword exclusions take effect on existing candidates immediately" do
    product = catalog
    @ad.update!(optimization_settings: { "price_max" => 1000 })
    assert_not ProductAds::Providers.allowed?(product, @ad)
    @ad.update!(optimization_settings: { "excluded_keywords" => ["携帯"] })
    assert_not ProductAds::Providers.allowed?(product, @ad)
    @ad.update!(ad_type: "rakuten_auto", optimization_settings: {})
    assert_not ProductAds::Providers.allowed?(product, @ad)
  end
  test "cross EC continues when one catalog fails and records per provider outcomes" do
    @ad.update!(ad_type: "ec_auto")
    ENV.update("LINKSHARE_API_TOKEN" => "test", "LINKSHARE_MERCHANT_ID" => "999")
    with_product_http(->(url, **) { url.include?("linksynergy") ? (raise ProductAds::Http::Error, "mock") : JSON.generate("hits" => [@item]) }) do
      run = ProductAds::Maintenance.call(@ad)
      assert_equal "partial", run.state
      assert_operator run.details.dig("yahoo", "products"), :>=, 1
      assert_equal "yahoo", @ad.ad_candidates.enabled.first.ad_product.provider
      assert run.details["weights"].present?
    end
  end
  test "provider names isolate conversion IDs and cancelled outcomes never earn revenue" do
    product = catalog
    csv = "external_id,order_id,merchant_id,sku,status,currency,commission,quantity,occurred_at,source_updated_at\nevent,order,456,shop_item,pending,JPY,100,1,2026-12-01T12:00:00+09:00,2026-12-01T12:00:00+09:00\n"
    assert_equal 1, ProductAds::ConversionImport.call(csv, provider: "yahoo")
    record = AdConversion.find_by!(provider: "yahoo", external_id: "event")
    assert_equal product.id, record.ad_product_id
    assert_equal "product_only", record.attribution
    assert_nil record.page_key
    ProductAds::ConversionImport.call(csv.sub("pending", "cancelled").sub("2026-12-01T12:00:00+09:00\n", "2026-12-02T12:00:00+09:00\n"), provider: "yahoo")
    assert_equal "cancelled", record.reload.status
    ProductAds::ConversionImport.call(csv, provider: "yahoo")
    assert_equal "cancelled", record.reload.status
    assert_equal 0, ProductAds::Performance.new(@ad).outcome(product.id, global: true)[:orders]
    assert_equal 1, AdConversion.where(provider: "yahoo", external_id: "event").count
  end
  test "scheduled maintenance respects intervals and disabled feature flag" do
    catalog
    with_product_http(JSON.generate("hits" => [@item])) { ProductAds::Maintenance.call(@ad) }
    count = @ad.ad_optimization_runs.count
    with_product_http(->(*) { flunk "Not due: no external calls" }) { ProductAds::ScheduledMaintenance.call }
    assert_equal count, @ad.ad_optimization_runs.count
    ENV.delete("PRODUCT_ADS_ENABLED")
    with_product_http(->(*) { flunk "Disabled: no external calls" }) { ProductAds::ScheduledMaintenance.call(force: true) }
  end
  test "cross provider exploration and pinned candidates survive a full established pool" do
    yahoo = catalog
    @ad.update!(ad_type: "ec_auto", optimization_settings: { "pool_size" => 5 })
    6.times do |i|
      product = AdProduct.create!(provider: "linkshare", external_id: "old#{i}", merchant_id: "999", name: "既存#{i}", affiliate_url: "https://click.linksynergy.com/fs-bin/click?id=publisher&mid=999", image_url: "https://example.com/image.jpg", available: true, expires_at: 1.hour.from_now)
      @ad.ad_candidates.create!(ad_product: product, state: "winner")
      AdDailyMetric.create!(affiliate_ad: @ad, ad_product_id: product.id, day: Date.current, level: "site", context_key: "all", placement: "manual", device: "desktop", impressions: 1000, viewed: 500, clicks: 100)
    end
    pinned = @ad.ad_candidates.order(:id).last
    pinned.update!(control: "active")
    ProductAds::Optimizer.new(@ad).optimize!
    assert @ad.ad_candidates.enabled.exists?(ad_product: yahoo)
    assert @ad.ad_candidates.enabled.exists?(id: pinned.id)
    weights = ProductAds::Optimizer.new(@ad).delivery_weights(@ad.ad_candidates.enabled.includes(:ad_product).to_a)
    assert_in_delta 1, weights.values.sum
    assert_operator weights.sum { |c,w| c.ad_product.provider == "yahoo" ? w : 0 }, :>=, 0.1
  end
  test "shared global product metrics inform another advertisement without inventing page outcomes" do
    product = catalog
    other = AffiliateAd.create!(key: "other-yahoo", ad_type: "yahoo_auto")
    other.ad_candidates.create!(ad_product: product)
    AdDailyMetric.create!(affiliate_ad: other, ad_product_id: product.id, day: Date.current, level: "site", context_key: "all", placement: "manual", device: "desktop", impressions: 1000, clicks: 100)
    row = ProductAds::Optimizer.new(@ad).rankings(@ad.ad_candidates.to_a, nodes: [["site", "all"], ["page", "/unknown"]]).first
    assert_operator row[:ctr], :>, 0.02
    assert_equal 0, row[:data][:orders]
  end

  test "database lease prevents a second scheduler from calling providers" do
    lease = AdMaintenanceLease.create!(key: "ec-products", token: "another-worker", expires_at: 10.minutes.from_now)
    with_product_http(->(*) { flunk "Concurrent scheduler must not call API" }) { ProductAds::ScheduledMaintenance.call(force: true) }
    assert_equal "another-worker", lease.reload.token
  end

  test "existing server timer starts once and remains gated by its environment flag" do
    flag = ENV["PRODUCT_ADS_SCHEDULER_ENABLED"]
    ENV.delete("PRODUCT_ADS_SCHEDULER_ENABLED")
    ProductAds::Scheduler.start
    assert_not ProductAds::Scheduler.running?
    ENV["PRODUCT_ADS_SCHEDULER_ENABLED"] = "true"
    ProductAds::Scheduler.start
    assert ProductAds::Scheduler.running?
    thread = ProductAds::Scheduler.instance_variable_get(:@thread)
    ProductAds::Scheduler.start
    assert_same thread, ProductAds::Scheduler.instance_variable_get(:@thread)
  ensure
    thread&.kill&.join
    ProductAds::Scheduler.instance_variable_set(:@thread, nil)
    flag.nil? ? ENV.delete("PRODUCT_ADS_SCHEDULER_ENABLED") : ENV["PRODUCT_ADS_SCHEDULER_ENABLED"] = flag
  end

end
