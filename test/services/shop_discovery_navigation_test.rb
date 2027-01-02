require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"
require_relative "../support/shop_discovery_navigation_helpers"

class ShopDiscoveryNavigationTest < ActiveSupport::TestCase
  include SeoSnapshotTestHelpers

  include ShopDiscoveryNavigationHelpers
  setup { seed_discovery_navigation }

  test "single definition and local siblings do not enumerate nationwide contexts" do
    with_precomputed_seo_snapshot do
      pages = ShopDiscoveryPages.new
      expected = pages.definitions.to_h { |entry| [ entry[:path], entry ] }
      pages.define_singleton_method(:contexts) { raise "public URL must not enumerate all contexts" }
      pages.define_singleton_method(:definitions) { raise "public URL must not enumerate all definitions" }
      expected.each { |path, entry| assert_equal entry, pages.definition(path), path }
      assert_nil pages.definition("/stations/not-a-station/hours/daytime")
      links = pages.published_for_base("/areas/suita/genre/izakaya")
      assert links.any? { |entry| entry[:filter] == "equipment/all-you-can-drink" }
      assert links.all? { |entry| entry[:base] == "/areas/suita/genre/izakaya" && pages.decision(entry)[:published] }
      entry = pages.definition("/areas/suita/genre/izakaya/equipment/all-you-can-drink")
      pages.define_singleton_method(:context_paths) { |_| raise "public scope must not build global membership indexes" }
      assert_equal 10, pages.scope(entry).count
      moved = Shop.find(pages.ids(entry).first)
      moved.update_columns(nearest_station: "豊津駅から100m")
      station = pages.definition("/stations/esaka/genre/izakaya/equipment/all-you-can-drink")
      assert_equal 9, pages.scope(station).count
    end
  end

  test "related links retain genre and attribute and exclude unrelated municipalities" do
    pages = ShopDiscoveryPages.new
    entry = pages.definition("/areas/suita/genre/izakaya/equipment/all-you-can-drink")
    guide = ShopDiscoveryPageGuide.new(pages: pages, entry: entry)
    assert guide.same_context.all? { |item| item[:base] == entry[:base] && item[:path] != entry[:path] }
    assert guide.related_contexts.all? { |item| item[:filter] == entry[:filter] && item[:context]["genre_key"] == "genre/izakaya" }
    assert guide.related_contexts.none? { |item| item[:path].include?("osaka-kita") }
    assert_includes guide.parent_links.map { |link| link[:path] }, "/areas/suita/genre/izakaya"
  end

  test "attribute articles match actual introduced approved shops and link back to useful conditions" do
    pages = ShopDiscoveryPages.new
    entry = pages.definition("/areas/suita/equipment/all-you-can-drink")
    assert pages.decision(entry)[:published]
    shop = Shop.find(pages.ids(entry).first)
    article = Article.create!(title: "条件を確認して選ぶ", slug: "condition-navigation", body: "[shop id=#{shop.id}]", published: true, published_at: 1.day.ago)
    links = ArticlePageLinks.new
    assert_includes links.for_listing(path: entry[:path], shop_ids: pages.ids(entry)).map(&:id), article.id
    assert_includes links.for_article(article).map { |link| link[:path] }, entry[:path]
    shop.update_columns(approved: false)
    assert_empty ArticlePageLinks.new.for_listing(path: entry[:path], shop_ids: pages.ids(entry))
  end
end
