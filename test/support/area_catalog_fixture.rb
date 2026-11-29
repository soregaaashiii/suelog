module AreaCatalogFixture
  def setup_area_catalog
    ShopAreaMembership.delete_all; AreaClosure.delete_all; AreaLink.delete_all; AreaNode.delete_all
    Areas::Indexer.clear_cache!
    Shop.update_all(approved: false)
    @region = area_node("region:test", "テスト地方", "region")
    @tokyo = area_node("pref:東京都", "東京都", "prefecture", prefecture: "東京都")
    @osaka = area_node("pref:大阪府", "大阪府", "prefecture", prefecture: "大阪府")
    @edogawa = area_node("municipality:東京都:江戸川区", "江戸川区", "municipality", prefecture: "東京都", municipalities: ["江戸川区"])
    @kita = area_node("municipality:大阪府:大阪市北区", "大阪市北区", "municipality", prefecture: "大阪府", municipalities: ["大阪市北区"])
    @suita = area_node("municipality:大阪府:吹田市", "吹田市", "municipality", prefecture: "大阪府", municipalities: ["吹田市"])
    @umeda = area_node("market:umeda", "梅田・大阪駅周辺", "major", prefecture: "大阪府", municipalities: ["大阪市北区"], station_aliases: ["東梅田"])
    @umeda.update!(legacy_key: "market:umeda", aliases: ["梅田", "うめだ"], priority: 100)
    [[@region, @tokyo], [@region, @osaka], [@tokyo, @edogawa], [@osaka, @kita], [@osaka, @suita], [@kita, @umeda]].each { |parent, child| AreaLink.create!(parent: parent, child: child) }
    Areas::Graph.rebuild!
    Geocoder.configure(lookup: :test); Geocoder::Lookup::Test.set_default_stub([])
  end
  def area_node(key, name, kind, **context)
    AreaNode.create!(key: key, name: name, kind: kind, aliases: [], context: context.stringify_keys)
  end
  def area_shop(name, address:, station:, genre: "カフェ", **attributes)
    Shop.create!({ name: name, address: address, nearest_station: station, genre: genre, approved: true,
      smoking_area: :all_smoking, smoking_type: :both_ok, last_confirmed_on: Date.current }.merge(attributes))
  end
end
