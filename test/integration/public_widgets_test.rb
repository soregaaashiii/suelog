require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"
require_relative "../support/search_console_test_helpers"

class PublicWidgetsTest < ActionDispatch::IntegrationTest
  include SeoSnapshotTestHelpers
  include SearchConsoleTestHelpers
  setup do
    seed_gsc_catalog
    EmbedsController::LIMIT_STORE.clear
    @shop = Shop.approved.first
  end

  test "readonly cards can be framed and expose no ads or extra click measurements" do
    assert_no_difference [ "PageView.count", "ShopClick.count" ] do
      get embed_shop_path(@shop), headers: { "User-Agent" => "Mozilla/5.0 Chrome/138.0" }
      assert_response :success
    end
    assert_nil response.headers["X-Frame-Options"]
    assert_includes response.headers["Content-Security-Policy"], "frame-ancestors *"
    assert_equal "noindex, follow", response.headers["X-Robots-Tag"]
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "h1", text: @shop.name
    assert_select "script", count: 0
    assert_select 'a[href*="utm_source=widget"]'
    assert_select 'a[href*="affiliate"]', count: 0
    @shop.update_columns(on_hold: true)
    get embed_shop_path(@shop)
    assert_response :not_found
  end

  test "area sample uses existing published geography and at most five current public records" do
    with_precomputed_seo_snapshot do
      get embed_area_path(slug: "suita")
      assert_response :success
      assert_select "li", maximum: 5, minimum: 1
      assert_select "p", text: /一部を紹介/
      get embed_area_path(slug: "invented")
      assert_response :not_found
    end
  end

  test "code generator escapes markup and search widget does not call external services" do
    get widgets_path(shop_id: @shop.id, variant: "badge")
    assert_response :success
    assert_select "textarea", text: /<iframe/
    assert_select 'iframe[src*="variant=badge"]'
    assert_select 'meta[name="robots"][content="noindex,follow"]'
    get embed_search_path
    assert_response :success
    assert_select 'form[action="https://suelog.jp/"][method="get"]'
    assert_select 'input[name="utm_source"][value="widget"]'
    assert_select "script", count: 0
  end
  test "advanced seat and tobacco time restrictions are displayed without an opening-hours query" do
    @shop.update_columns(smoking_area: 1, smoking_type: 1, smoking_condition_schedules: {
      "primary" => { "mode" => "custom", "hours_text" => "月 15:00-21:00", "seat_location" => "counter" }
    })
    get embed_shop_path(@shop)
    assert_response :success
    assert_select "main", text: /カウンター席/
    assert_select "main", text: /月 15:00-21:00/
    assert_select "main", text: /加熱式/
    assert_select "main", text: /現在は喫煙不可/, count: 0
  end
  test "copied embed code preserves escaped hostile titles instead of producing script elements" do
    name = '店舗"></textarea><script>bad()</script><iframe title="'
    @shop.update_columns(name: name)
    get widgets_path(shop_id: @shop.id)
    assert_response :success
    code = css_select("textarea").sole.text
    parsed = Nokogiri::HTML.fragment(code)
    assert_equal 1, parsed.css("iframe").size
    assert_empty parsed.css("script")
    assert_equal name, parsed.at_css("iframe")["title"]
    assert_select "script", text: "bad()", count: 0
  end
end
