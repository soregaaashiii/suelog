require "test_helper"
require_relative "../../support/area_catalog_fixture"
class AreasCatalogTest < ActiveSupport::TestCase
  include AreaCatalogFixture
  setup { setup_area_catalog }
  teardown { Areas::Indexer.clear_cache! }
  test "exact address and final station statement build nationwide searchable memberships" do
    shop = area_shop("東京店", address: "日本、〒133-0056 東京都江戸川区南小岩1-1", station: "小岩駅から100m")
    station = AreaNode.find_by!(kind: "station", name: "小岩駅")
    assert_equal [shop.id], @tokyo.shop_scope.pluck(:id)
    assert_equal [shop.id], @edogawa.shop_scope.pluck(:id)
    assert_equal [shop.id], station.shop_scope.pluck(:id)
    assert_equal 1, Areas::Catalog.counts([@region.id])[@region.id]
    assert_equal [], Areas::Catalog.visible([@osaka])
    assert_equal [station.id], Areas::Catalog.search("小岩").map { |row| row[:id] }
  end
  test "same named stations stay separate by municipality and search results show context" do
    a = area_shop("東京中央", address: "東京都江戸川区一之江1-1", station: "中央駅")
    b = area_shop("大阪中央", address: "大阪府大阪市北区梅田1-1", station: "中央駅")
    stations = Areas::Catalog.search("中央駅")
    assert_equal 2, stations.size
    assert stations.any? { |row| row[:label].include?("東京都") }
    assert stations.any? { |row| row[:label].include?("大阪府") }
    sets = stations.map { |row| AreaNode.find(row[:id]).shop_scope.pluck(:id) }
    assert_includes sets, [a.id]
    assert_includes sets, [b.id]
  end
  test "major areas are inferred only from explicit configured station or area aliases" do
    shop = area_shop("梅田店", address: "大阪府大阪市北区曽根崎1-1", station: "東梅田駅から100m")
    assert_equal [shop.id], @umeda.shop_scope.pluck(:id)
    assert_equal "梅田・大阪駅周辺", Areas::Catalog.popular.first[:name]
    assert_equal [@umeda.id], Areas::Catalog.search("うめだ").select { |row| row[:kind] == "major" }.map { |row| row[:id] }
    other = area_shop("不明エリア", address: "大阪府吹田市江坂町1-1", station: "東梅田駅")
    refute_includes @umeda.shop_scope.pluck(:id), other.id
  end
  test "manual multi area memberships deduplicate parent results and survive automatic refresh" do
    shop = area_shop("両エリア", address: "大阪府大阪市北区梅田1-1", station: "")
    shared = area_node("manual:shared", "広域エリア", "major")
    Areas::Graph.attach(@kita, shared); Areas::Graph.attach(@suita, shared)
    ShopAreaMembership.create!(shop: shop, area_node: shared, source: "manual")
    Areas::Indexer.sync(shop)
    assert_equal 1, @osaka.shop_scope.where(id: shop.id).count
    assert_equal 1, Areas::Catalog.counts([@osaka.id])[@osaka.id]
    assert_equal [shop.id], @suita.shop_scope.pluck(:id)
    assert_equal "manual", shop.shop_area_memberships.find_by!(area_node: shared).source
  end
  test "ambiguous municipality without prefecture is never silently assigned" do
    a = area_node("municipality:東京都:府中市", "府中市", "municipality", prefecture: "東京都", municipalities: ["府中市"])
    h = area_node("pref:広島県", "広島県", "prefecture", prefecture: "広島県")
    b = area_node("municipality:広島県:府中市", "府中市", "municipality", prefecture: "広島県", municipalities: ["府中市"])
    Areas::Graph.attach(@tokyo, a); Areas::Graph.attach(@region, h); Areas::Graph.attach(h, b)
    Areas::Indexer.clear_cache!
    unknown = area_shop("曖昧住所", address: "府中市宮町1-1", station: "府中駅")
    assert_equal 0, unknown.shop_area_memberships.count
    known = area_shop("特定住所", address: "東京都府中市宮町1-1", station: "府中駅")
    assert_includes a.shop_scope.pluck(:id), known.id
    refute_includes b.shop_scope.pluck(:id), known.id
  end
  test "updated addresses reclassify automatically without changing manual assignments" do
    shop = area_shop("移転", address: "東京都江戸川区小岩1-1", station: "小岩駅")
    shop.update!(address: "大阪府大阪市北区梅田1-1", nearest_station: "東梅田駅")
    assert_equal [], @tokyo.shop_scope.pluck(:id)
    assert_equal [shop.id], @osaka.shop_scope.pluck(:id)
    shop.update!(on_hold: true)
    assert_equal [], Areas::Catalog.children(@region)
  end
  test "graph supports arbitrary depth and rejects cycles" do
    detail = area_node("detail:test", "東口", "detail")
    Areas::Graph.attach(@umeda, detail)
    deeper = area_node("detail:deeper", "駅前通り", "detail")
    Areas::Graph.attach(detail, deeper)
    assert AreaClosure.exists?(ancestor_id: @region.id, descendant_id: deeper.id)
    assert_raises(ActiveRecord::RecordInvalid) { Areas::Graph.attach(deeper, @region) }
  end
  test "master import is idempotent and preserves administrator edits" do
    Areas::Bootstrap.call
    pref = AreaNode.find_by!(key: "pref:東京都")
    pref.update!(priority: 333)
    before = AreaNode.count
    Areas::Bootstrap.call
    assert_equal before, AreaNode.count
    assert_equal 333, pref.reload.priority
    assert_equal 47, AreaNode.where(kind: "prefecture").count
    assert AreaNode.exists?(key: "municipality:東京都:江戸川区")
  end
  test "prefecture remains searchable when the municipality is unknown" do
    shop = area_shop("住所の一部のみ", address: "東京都未登録地区1-1", station: "不明駅")
    assert_equal [@tokyo.id], shop.shop_area_memberships.pluck(:area_node_id)
    assert_equal [shop.id], @tokyo.shop_scope.pluck(:id)
  end
  test "display name edits preserve address matching and disabled stations are not recreated" do
    @edogawa.update!(name: "江戸川区全域")
    shop = area_shop("小岩店", address: "東京都江戸川区南小岩1-1", station: "小岩駅")
    node = AreaNode.find_by!(kind: "station", name: "小岩駅")
    node.update!(active: false)
    Areas::Indexer.clear_cache!
    Areas::Indexer.sync(shop)
    assert_equal [shop.id], @edogawa.shop_scope.pluck(:id)
    assert_equal 1, AreaNode.where(kind: "station", name: "小岩駅").count
    assert_equal [], Areas::Catalog.search("小岩")
  end
  test "exact area matches precede higher priority stations in the same prefecture" do
    area_shop("梅田対象", address: "大阪府大阪市北区梅田1-1", station: "東梅田駅")
    assert_equal @osaka.id, Areas::Catalog.search("大阪府").first[:id]
  end
  test "reimport preserves administrator hierarchy edits" do
    Areas::Bootstrap.call
    ward = AreaNode.find_by!(key: "municipality:東京都:江戸川区")
    ward.parent_links.delete_all
    Areas::Graph.attach(@osaka, ward)
    Areas::Bootstrap.call
    assert_equal [@osaka.id], ward.parents.ids
  end

  test "successive shops at the same newly discovered station are all indexed" do
    first = area_shop("同駅一店目", address: "大阪府大阪市北区梅田1-1", station: "東梅田駅")
    second = area_shop("同駅二店目", address: "大阪府大阪市北区梅田2-1", station: "東梅田駅")
    assert_equal [first.id, second.id].sort, @kita.shop_scope.pluck(:id).sort
    assert_equal 1, AreaNode.where(kind: "station", name: "東梅田駅").count
  end

end
