require "test_helper"
require_relative "../../support/product_ad_http_stub"
class ProductAdsCatalogTest < ActiveSupport::TestCase
  include ProductAdHttpStub
  setup do
    @keys = %w[LINKSHARE_API_TOKEN LINKSHARE_MERCHANT_ID RAKUTEN_APPLICATION_ID RAKUTEN_ACCESS_KEY]
    @original = ENV.to_h.slice(*@keys)
    @keys.each { |key| ENV[key] = "test" }
    ENV["LINKSHARE_MERCHANT_ID"] = "123"
    @ad = AffiliateAd.create!(key: "catalog-test", ad_type: "rakuten_auto", optimization_settings: { "searches" => [{ "keyword" => "灰皿", "category" => "灰皿" }] })
    @xml = '<result><item><mid>123</mid><sku>shop:item</sku><productname>灰皿</productname><price currency="JPY">1200</price><linkurl>https://click.linksynergy.com/fs-bin/click?id=publisher&amp;mid=123</linkurl><imageurl>https://example.com/product.png</imageurl></item></result>'
  end
  teardown { @keys.each { |key| @original.key?(key) ? ENV[key] = @original[key] : ENV.delete(key) } }
  test "exact official product code supplements stock without importing native affiliate rates" do
    fake = ->(url, **options) do
      if url.include?("linksynergy")
        @xml
      else
        assert_equal "shop:item", options[:params][:itemCode]
        JSON.generate("Items" => [{ "itemCode" => "shop:item", "itemPrice" => 1100, "availability" => 1, "reviewAverage" => 4.5, "reviewCount" => 5, "affiliateRate" => 99, "affiliateUrl" => "https://evil.example" }])
      end
    end
    with_product_http(fake) { assert_equal 1, ProductAds::Catalog.new(@ad).refresh }
    product = @ad.ad_products.first
    assert product.available?
    assert_equal 1100, product.price
    assert_nil product.commission_rate
    assert_includes product.affiliate_url, "linksynergy"
    ENV.delete("RAKUTEN_ACCESS_KEY")
    with_product_http(@xml) { ProductAds::Catalog.new(@ad).refresh }
    assert_nil product.reload.available
    assert_not_includes AdProduct.deliverable, product
  end
  test "unmatched codes do not fabricate availability" do
    fake = ->(url, **) { url.include?("linksynergy") ? @xml : JSON.generate("Items" => [{ "itemCode" => "other:product", "availability" => 1 }]) }
    with_product_http(fake) { ProductAds::Catalog.new(@ad).refresh }
    assert_nil @ad.ad_products.first.available
  end
end
