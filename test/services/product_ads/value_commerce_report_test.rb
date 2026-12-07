require "test_helper"
require_relative "../../support/product_ad_http_stub"
class ProductAdsValueCommerceReportTest < ActiveSupport::TestCase
  include ProductAdHttpStub
  setup do
    @keys = %w[VALUECOMMERCE_REPORT_CLIENT_KEY VALUECOMMERCE_REPORT_CLIENT_SECRET VALUECOMMERCE_REPORT_MERCHANT_ID VALUECOMMERCE_PID]
    @saved = ENV.to_h.slice(*@keys)
    ENV.update("VALUECOMMERCE_REPORT_CLIENT_KEY" => "test-key", "VALUECOMMERCE_REPORT_CLIENT_SECRET" => "test-secret", "VALUECOMMERCE_REPORT_MERCHANT_ID" => "999", "VALUECOMMERCE_PID" => "456")
    @row = { "transactionOid" => 12345, "merchantOid" => 999, "orderDate" => "2026-12-01 12:00:00", "updDate" => "2026-12-02 12:00:00", "approvalStatus" => "P", "affilPayment" => 120, "itemQuantity" => 2 }
  end
  teardown { @keys.each { |key| @saved.key?(key) ? ENV[key] = @saved[key] : ENV.delete(key) } }
  def fetch(row = @row)
    fake = ->(url, **options) do
      if url.include?("/auth/")
        assert_equal "client_credentials", options[:params][:grant_type]
        assert_equal "Bearer #{Base64.strict_encode64('test-key|test-secret')}", options[:headers]["Authorization"]
        JSON.generate("resultSet" => { "rowData" => { "bearer_token" => "mock-token" } })
      else
        assert_equal "999", options[:params][:merchant_oid]
        assert_equal "Bearer mock-token", options[:headers]["Authorization"]
        JSON.generate("resultSet" => { "responseInfo" => { "nextOffset" => -1 }, "rowData" => [row] })
      end
    end
    with_product_http(fake) { ProductAds::ValueCommerceReport.call }
  end
  test "official order totals stay unassigned and repeated fetch updates rather than duplicates" do
    assert_equal 1, fetch
    conversion = AdConversion.find_by!(provider: "yahoo", external_id: "12345")
    assert_equal 120, conversion.commission
    assert_equal "pending", conversion.status
    assert_nil conversion.ad_product_id
    assert_nil conversion.page_key
    assert_equal "unattributed", conversion.attribution
    assert_equal 1, fetch(@row.merge("approvalStatus" => "A", "updDate" => "2026-12-03 12:00:00"))
    assert_equal "confirmed", conversion.reload.status
    assert_equal 1, fetch
    assert_equal "confirmed", conversion.reload.status
    assert_equal 1, AdConversion.where(provider: "yahoo", external_id: "12345").count
    fetch(@row.merge("approvalStatus" => "C", "updDate" => "2026-12-04 12:00:00"))
    assert_equal "rejected", conversion.reload.status
  end
  test "other merchants are not imported and missing credentials make no calls" do
    assert_equal 0, fetch(@row.merge("merchantOid" => 888))
    ENV.delete("VALUECOMMERCE_REPORT_CLIENT_SECRET")
    with_product_http(->(*) { flunk "No request without config" }) { assert_equal 0, ProductAds::ValueCommerceReport.call }
  end
end
