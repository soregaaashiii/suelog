require "test_helper"
require_relative "../support/search_console_test_helpers"

class SeoUtilityPagesTest < ActionDispatch::IntegrationTest
  include SearchConsoleTestHelpers
  UA = { "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }.freeze
  setup do
    seed_gsc_catalog
    @shop = Shop.approved.first
  end

  test "edit and report forms remain usable but are not indexable storefront copies" do
    [ new_shop_shop_edit_request_path(@shop), done_shop_shop_edit_requests_path(@shop), new_shop_shop_report_path(@shop) ].each do |path|
      get path, headers: UA
      assert_response :success
      assert_equal "noindex, follow", response.headers["X-Robots-Tag"]
      assert_select "meta[name='robots'][content='noindex,follow']"
      assert_select "a[href='#{shop_path(@shop)}']"
    end
    get shop_path(@shop), headers: UA
    assert_response :success
    assert_nil response.headers["X-Robots-Tag"]
    assert_select "meta[name='robots'][content='index,follow']"
  end

  test "article redirects keep human tracking while intermediate URLs are noindex and not prefetched" do
    article = Article.create!(title: "紹介記事", slug: "seo-utility-control", body: "[shop id=#{@shop.id}]", published: true, published_at: 1.day.ago)
    get article_path(article), headers: UA
    assert_response :success
    assert_nil response.headers["X-Robots-Tag"]
    assert_select "meta[name='robots'][content='index,follow']"
    assert_select "a[href*='track_shop_click'][data-turbo-prefetch='false']"
    assert_difference("ShopClick.count", 1) do
      get track_shop_click_article_path(article), params: { shop_id: @shop.id }, headers: UA
    end
    assert_redirected_to shop_path(@shop)
    assert_equal "noindex, follow", response.headers["X-Robots-Tag"]
  end
end
