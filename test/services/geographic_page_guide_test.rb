require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"
require_relative "../support/search_console_test_helpers"

class GeographicPageGuideTest < ActiveSupport::TestCase
  include SeoSnapshotTestHelpers
  include SearchConsoleTestHelpers
  setup { seed_gsc_catalog }

  test "condition counts are intersections with the selected page not the whole parent" do
    guide = build_guide("region", "suita", "genre", "izakaya")
    assert_match(/掲載20件のうち.*12件/, guide.overview)
    assert_equal [ 12, 0, 0, 12 ], guide.conditions.map { |r| r[:count] }
    assert_equal 12, guide.conditions.first[:destination_count]
    assert_nil guide.conditions.first[:path], "same genre subset keeps its parent canonical"
    assert_empty guide.other_stations
    seat = build_guide("region", "suita", "smoking", "seat-smoking")
    assert_equal 15, seat.conditions.first[:count]
    assert_nil seat.conditions.first[:path]
    assert_empty seat.genre_links, "duplicate compound pages are not offered as new destinations"
  end

  test "unverified shops retain paper registration but not confirmed place badges" do
    Shop.where(genre: "居酒屋").update_all(smoking_unverified: true)
    Rails.cache.clear
    guide = build_guide("region", "suita")
    assert_match(/20件/, guide.overview)
    assert_equal [ 3, 5, 0, 20 ], guide.conditions.map { |r| r[:count] }
    assert guide.conditions.first(3).all? { |r| r[:path].nil? }
  end

  test "station links use the same municipality published pages and preserve eligible facets" do
    add_station("天満駅", 20, 12)
    add_station("扇町駅", 15, 10)
    add_station("天神橋筋六丁目駅", 10, 10)
    add_station("大阪天満宮駅", 1, 1)
    add_station("淀屋橋駅", 15, 10)
    Shop.where("name LIKE ?", "淀屋橋駅%").update_all(address: "大阪府大阪市中央区北浜1-1")
    Rails.cache.clear
    guide = build_guide("station", "temma", "genre", "izakaya")
    assert_equal [ "/stations/ogimachi/genre/izakaya" ], guide.other_stations.map { |r| r[:path] }
    assert_equal [ 10 ], guide.other_stations.map { |r| r[:count] }
    assert guide.other_stations.none? { |r| r[:path].include?("esaka") || r[:path].include?("osaka-temmangu") }
    base = build_guide("station", "temma")
    assert_match(/天満駅が登録された最寄駅/, base.overview)
    assert base.other_stations.all? { |r| !r[:path].include?("/genre/") }
  end

  test "reviewed nationwide municipalities link stations without name based cross city matches" do
    city = AreaNode.create!(key: "guide-city", name: "新宿区", kind: "municipality")
    other = AreaNode.create!(key: "guide-other", name: "別の市", kind: "municipality")
    stations = [ city, city, other ].each_with_index.map do |parent, i|
      station = AreaNode.create!(key: "guide-station-#{i}", name: "同名駅", kind: "station")
      AreaClosure.create!(ancestor_id: station.id, descendant_id: station.id)
      AreaClosure.create!(ancestor_id: parent.id, descendant_id: station.id)
      add_station("全国#{i}駅", 15, 10)
      Shop.where("name LIKE ?", "全国#{i}駅%").pluck(:id).each do |id|
        ShopAreaMembership.create!(shop_id: id, area_node_id: station.id, source: "manual")
      end
      station
    end
    Rails.cache.clear
    guide = build_guide("station", "station-#{stations.first.id}", "genre", "izakaya")
    assert_equal [ "/stations/station-#{stations[1].id}/genre/izakaya" ], guide.other_stations.map { |link| link[:path] }
  end

  test "guide uses the existing cached snapshot with no additional database queries" do
    with_precomputed_seo_snapshot do
      directory = GeographicDirectory.new
      directory.statistics
      facets = GeographicFacets.new(directory)
      guide = GeographicPageGuide.new(directory: directory, facets: facets, entry: directory.definition("station", "esaka"))
      queries = []
      callback = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        guide.overview
        guide.conditions
        guide.genre_links
        guide.other_stations
      end
      assert_empty queries
    end
  end

  test "shared municipality membership stops on a match without materializing intersections" do
    [ [], [ 1 ], [ 1000 ], [ 2000 ] ].product([ [], [ 1 ], [ 999 ], [ 2000 ] ]).each do |origin_ids, target_ids|
      region_ids = (1..1000).to_a
      expected = (region_ids & origin_ids).any? && (region_ids & target_ids).any?
      region_ids.define_singleton_method(:&) { |_| raise "full intersection materialized" }
      origin = { "regions" => [ "city" ], "key" => "origin" }
      target = { "regions" => [ "city" ], "key" => "target" }
      directory = Object.new
      directory.define_singleton_method(:definition) { |*_args| { "key" => "region" } }
      values = { "origin" => origin_ids, "target" => target_ids, "region" => region_ids }
      directory.define_singleton_method(:stats) { |entry| { "ids" => values.fetch(entry.fetch("key")) } }
      guide = GeographicPageGuide.new(directory: directory, facets: nil, entry: origin)
      assert_equal expected, guide.send(:same_registered_region?, target)
      assert_equal expected, guide.send(:same_registered_region?, target)
    end
  end

  private

  def build_guide(kind, slug, facet_kind = nil, facet_slug = nil)
    directory = GeographicDirectory.new
    facets = GeographicFacets.new(directory)
    GeographicPageGuide.new(directory: directory, facets: facets, entry: directory.definition(kind, slug), facet: facet_kind && facets.definition(facet_kind, facet_slug))
  end

  def add_station(station, count, izakaya)
    now = Time.current
    Shop.insert_all!(Array.new(count) do |i|
      { name: "#{station}#{i}", address: "大阪府大阪市北区天神橋1-1", nearest_station: "#{station}から100m", genre: i < izakaya ? "居酒屋" : "カフェ",
        approved: true, on_hold: false, smoking_unverified: false, smoking_area: 1, smoking_type: 0, created_at: now, updated_at: now }
    end)
  end
end
