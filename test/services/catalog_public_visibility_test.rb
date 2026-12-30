require "test_helper"
require_relative "../support/area_catalog_fixture"
require_relative "../support/genre_catalog_fixture"

class CatalogPublicVisibilityTest < ActiveSupport::TestCase
  include AreaCatalogFixture
  include GenreCatalogFixture

  setup do
    setup_area_catalog
    setup_genre_catalog
    Rails.cache.clear
  end

  test "narrow public ID joins retain distinct counts and latest resolved report visibility" do
    shops = [
      genre_shop("approved", genre: "カフェ"),
      genre_shop("confirmed", genre: "カフェ", approved: false, on_hold: true, hold_reason: "was_non_smoking"),
      genre_shop("report", genre: "カフェ", approved: false, on_hold: true, hold_reason: "通報対応"),
      genre_shop("closed", genre: "カフェ", approved: false, on_hold: true, hold_reason: "closed"),
      genre_shop("pending", genre: "カフェ", approved: false)
    ]
    report = shops[2]
    ShopReport.create!(shop: report, status: :resolved, reason: "禁煙になった")
    shops.each do |shop|
      [@umeda, @kita].each { |node| ShopAreaMembership.find_or_create_by!(shop: shop, area_node: node) { |m| m.source = "manual" } }
    end
    [true, false].each do |include_report|
      unless include_report
        ShopReport.create!(shop: report, status: :resolved, reason: "閉店した")
        Rails.cache.clear
      end
      ids = [@umeda.id, @kita.id, @osaka.id]
      expected = ShopAreaMembership.joins(:shop).merge(Shop.public_listing)
        .joins("INNER JOIN area_closures ON area_closures.descendant_id = shop_area_memberships.area_node_id")
        .where(area_closures: { ancestor_id: ids }).group("area_closures.ancestor_id").distinct.count(:shop_id)
      assert_equal expected, Areas::Catalog.counts(ids)
      assert_equal include_report ? 3 : 2, Areas::Catalog.counts(ids).fetch(@umeda.id)
      genre_ids = [category("cafe").id, genre_named("カフェ").id]
      expected = ShopGenreMembership.joins(:shop).merge(Shop.public_listing)
        .joins("INNER JOIN genre_closures ON genre_closures.descendant_id = shop_genre_memberships.genre_node_id")
        .where(genre_closures: { ancestor_id: genre_ids }).group("genre_closures.ancestor_id").distinct.count(:shop_id)
      assert_equal expected, Genres::Catalog.counts(genre_ids)
      popular = Areas::Catalog.popular.find { |item| item[:id] == @umeda.id }
      assert_equal include_report ? 3 : 2, popular.fetch(:count)
    end
  end
end
