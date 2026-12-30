require "test_helper"

class SearchMasterPreparationTest < ActiveSupport::TestCase
  setup do
    AreaClosure.delete_all
    GenreClosure.delete_all
    ShopAreaMembership.delete_all
    ShopGenreMembership.delete_all
    @area = AreaNode.create!(key: "seo-build-test-area", name: "構築確認", kind: "municipality")
    @genre = GenreNode.create!(key: "seo-build-test-genre", name: "構築確認")
    AreaClosure.create!(ancestor_id: @area.id, descendant_id: @area.id)
    GenreClosure.create!(ancestor_id: @genre.id, descendant_id: @genre.id)
    ShopAreaMembership.create!(area_node_id: @area.id, shop_id: Shop.first!.id, source: "manual")
    ShopGenreMembership.create!(genre_node_id: @genre.id, shop_id: Shop.first!.id, source: "manual")
  end

  test "prepared masters skip full refresh and explicit force retains maintenance" do
    assert_empty SearchMasterPreparation.required
    assert_equal %w[areas:refresh genres:refresh], SearchMasterPreparation.required(force: true)
  end

  test "missing memberships or closures trigger their own initialization" do
    ShopAreaMembership.delete_all
    assert_equal ["areas:refresh"], SearchMasterPreparation.required
    GenreClosure.delete_all
    assert_equal %w[areas:refresh genres:refresh], SearchMasterPreparation.required
  end
end
