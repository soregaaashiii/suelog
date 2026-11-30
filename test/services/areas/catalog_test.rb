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

  test "station extraction rejects prose and removes only explicit field labels" do
    parser = Areas::Indexer.new(catalog: [])
    assert_equal "難波駅(南海本線)", parser.station_name("難波駅（南海本線）")
    assert_equal "天王寺駅前駅", parser.station_name("天王寺駅前駅")
    assert_equal "桜川駅", parser.station_name("交通手段\t 桜川駅")
    assert_equal "心斎橋駅", parser.station_name("案内文\n心斎橋駅から1,000m")
    assert_equal "なかもず駅(大阪メトロ)", parser.station_name("なかもず駅（大阪メトロ）")
    ["お尋ねください難波駅", "お訪ね下さい大阪難波駅", "南海電車難波直結難波駅(南海)", "地下鉄御堂筋線なんばなんば駅(大阪メトロ)", "車JR難波駅", "閉店大阪難波駅", "心斎橋筋沿いクリスタ長堀出てすぐ心斎橋駅", "交通手段", "徒歩3分", "ご連絡ください", "東京駅から大阪駅"].each do |raw|
      assert_nil parser.station_name(raw), raw
    end
  end

  test "same station in neighbouring wards shares one identity and noisy names recover only known stations" do
    ward = area_node("municipality:大阪府:大阪市中央区", "大阪市中央区", "municipality", prefecture: "大阪府", municipalities: ["大阪市中央区"])
    Areas::Graph.attach(@osaka, ward)
    Areas::Indexer.clear_cache!
    a = area_shop("北区側", address: "大阪府大阪市北区梅田1-1", station: "心斎橋駅")
    b = area_shop("中央区側", address: "大阪府大阪市中央区南船場1-1", station: "心斎橋駅")
    c = area_shop("案内混入", address: "大阪府大阪市中央区南船場2-1", station: "心斎橋筋沿いクリスタ長堀出てすぐ心斎橋駅")
    assert_equal 1, AreaNode.where(kind: "station", name: "心斎橋駅").count
    node = AreaNode.find_by!(kind: "station", name: "心斎橋駅")
    assert_equal [a.id, b.id, c.id].sort, node.shop_scope.pluck(:id).sort
    refute AreaNode.exists?(name: c.nearest_station)
  end

  test "station cleanup preserves old searches and memberships while hiding duplicate choices" do
    a = area_shop("旧所属", address: "大阪府大阪市北区梅田1-1", station: "桜川駅")
    canonical = AreaNode.find_by!(kind: "station", name: "桜川駅")
    duplicate = area_node("station:old-ward", "桜川駅", "station", prefecture: "大阪府", municipalities: ["大阪市中央区"])
    noisy = area_node("station:noisy", "交通手段\t 桜川駅", "station", prefecture: "大阪府", municipalities: ["大阪市北区"])
    invalid = area_node("station:invalid", "お問い合わせください", "station", prefecture: "大阪府", municipalities: ["大阪市北区"])
    [duplicate, noisy].each do |node|
      Areas::Graph.attach(@kita, node)
      ShopAreaMembership.create!(shop: a, area_node: node, source: "manual")
    end
    assert Areas::StationCleanup.call(dry_run: true).any?
    assert_nil duplicate.reload.context["merged_into"]
    Areas::StationCleanup.call
    assert_equal canonical.id, duplicate.reload.context["merged_into"]
    assert_equal canonical.id, noisy.reload.context["merged_into"]
    assert_equal [a.id], duplicate.shop_scope.pluck(:id)
    assert_equal canonical.id, Areas::Catalog.visible([duplicate, noisy, canonical]).sole[:id]
    assert_equal "桜川駅", Areas::Catalog.serialize(noisy)[:name]
    assert_equal [canonical.id], Areas::Catalog.search("桜川").map { |row| row[:id] }
    refute invalid.reload.active?
    assert_equal "manual", a.shop_area_memberships.find_by!(area_node: duplicate).source
    assert_empty Areas::StationCleanup.call
  end

  test "same named stations in different cities remain separate after cleanup" do
    city = area_node("municipality:大阪府:茨木市", "茨木市", "municipality", prefecture: "大阪府", municipalities: ["茨木市"])
    Areas::Graph.attach(@osaka, city)
    Areas::Indexer.clear_cache!
    area_shop("大阪市側", address: "大阪府大阪市北区梅田1-1", station: "中央駅")
    area_shop("茨木市側", address: "大阪府茨木市駅前1-1", station: "中央駅")
    Areas::StationCleanup.call
    assert_equal 2, Areas::Catalog.search("中央駅").size
  end

  test "direction and repeated name prefixes resolve only against known stations" do
    known = ["古川橋駅", "高井田中央駅", "河内小阪駅", "大阪駅", "車道駅"]
    { "車古川橋駅" => "古川橋駅", "JR高井田中央高井田中央駅" => "高井田中央駅",
      "近鉄河内小阪河内小阪駅" => "河内小阪駅", "新大阪駅" => "新大阪駅", "車道駅" => "車道駅" }.each do |raw, expected|
      assert_equal expected, Areas::StationName.resolve(raw, known: known)
    end
    assert_nil Areas::StationName.resolve("JR高井田中央高井田中央駅", known: [])
    assert_nil Areas::StationName.resolve("バス河内山本駅", known: known)
    assert_equal "河内山本駅", Areas::StationName.resolve("バス河内山本駅", known: ["河内山本駅"])
  end

  test "cleanup renames a direction prefix using a known identity without retaining the bad name" do
    good = area_node("station:known", "古川橋駅", "station", prefecture: "大阪府", municipalities: ["大阪市北区"])
    bad = area_node("station:older", "車古川橋駅", "station", prefecture: "大阪府", municipalities: ["大阪市北区"])
    # Even an older contaminated record must end up displaying the resolved name.
    good.update!(key: "station:newer")
    Areas::StationCleanup.call
    assert_equal good.id, bad.reload.context["merged_into"]
    assert_equal "古川橋駅", bad.canonical.name
  end

  test "cleanup does not resolve directions to another contaminated repeated name" do
    ["十三駅", "十三十三駅", "阪急電車十三十三駅"].each_with_index do |name, index|
      area_node("station:repeat-#{index}", name, "station", prefecture: "大阪府", municipalities: ["大阪市北区"])
    end
    Areas::StationCleanup.call
    rows = AreaNode.where(key: ["station:repeat-0", "station:repeat-1", "station:repeat-2"])
    assert_equal ["十三駅"], rows.map { |node| node.canonical.name }.uniq
  end

end
