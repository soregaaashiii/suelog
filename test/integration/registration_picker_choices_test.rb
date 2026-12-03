require "test_helper"
require_relative "../support/area_catalog_fixture"
require_relative "../support/genre_catalog_fixture"

class RegistrationPickerChoicesTest < ActionDispatch::IntegrationTest
  include AreaCatalogFixture
  include GenreCatalogFixture
  setup do
    Rails.cache.clear
    setup_area_catalog
    setup_genre_catalog
    @station = area_node("station:empty", "江坂駅", "station")
    Areas::Graph.rebuild!
  end
  teardown { Rails.cache.clear; Areas::Indexer.clear_cache!; Genres::Indexer.clear_cache! }

  test "registration offers empty station and genre masters without changing search candidates" do
    [[area_choices_path, "江坂", @station.id], [genre_choices_path, "カフェ", genre_named("カフェ").id]].each do |path, query, id|
      get path, params: { q: query, registration: "1" }
      assert_response :success
      assert_includes response.parsed_body.fetch("results").map { |row| row["id"] }, id
      get path, params: { q: query }
      assert_response :success
      assert_not_includes response.parsed_body.fetch("results").map { |row| row["id"] }, id
      get path, params: { ids: id, registration: "1" }
      assert_includes response.parsed_body.fetch("results").map { |row| row["id"] }, id
    end
  end

  test "registration can browse empty genre categories and regional ancestors" do
    get genre_choices_path, params: { registration: "1" }
    assert_response :success
    assert_includes response.parsed_body.fetch("children").map { |row| row["id"] }, category("cafe").id
    get area_choices_path, params: { parent: @region.id, registration: "1" }
    assert_includes response.parsed_body.fetch("children").map { |row| row["id"] }, @osaka.id
  end

  test "nonstandard genre selection overrides stale optional genre text correctly" do
    node = GenreNode.create!(name: "登録専用の料理", key: "genre:registration-only", category: false)
    value = Genres::Catalog.serialize(node).fetch(:registration_value)
    post shops_path, params: { registration_genre_id: node.id, shop: { name: "新業態", nearest_station: "江坂駅", genre: value, genre_other: "以前の補足" } }
    assert_response :redirect
    shop = Shop.order(:id).last
    assert_equal "その他", shop.genre
    assert_equal "登録専用の料理", shop.genre_other
    assert_not shop.approved?
  end

  test "validation errors retain nested picker values and registration action" do
    node = genre_named("カフェ")
    post shops_path, params: { registration_area_id: @station.id, registration_genre_id: node.id,
      shop: { name: "", nearest_station: @station.name, genre: "カフェ" } }
    assert_response :unprocessable_entity
    assert_select "form#shop-form[action='#{shops_path}'][method='post']"
    assert_select "input[name='shop[nearest_station]'][value='江坂駅']"
    assert_select "input[name='shop[genre]'][value='カフェ']"
    assert_select "[data-area-picker-target='trigger']", text: /江坂駅/
    assert_select "[data-genre-picker-target='trigger']", text: /カフェ/
  end
end
