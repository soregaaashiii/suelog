require "test_helper"
require_relative "../support/seo_snapshot_test_helpers"
require_relative "../support/search_console_test_helpers"

class ShopDiscoveryLookupTest < ActiveSupport::TestCase
  include SeoSnapshotTestHelpers
  include SearchConsoleTestHelpers

  setup do
    seed_gsc_catalog
    ids = Shop.approved.order(:id).pluck(:id)
    Shop.where(id: ids.first(12)).update_all(private_room_type: 3)
    Shop.where(id: ids[4, 12]).update_all(all_you_can_drink_type: 2)
    Shop.where(id: ids.last(12)).update_all(budget_range: "1000〜1999")
  end

  test "direct lookup equals every compiled definition without enumerating global definitions or contexts" do
    compiled = ShopDiscoveryPages.new.definitions
    assert_operator compiled.size, :>, 100
    pages = ShopDiscoveryPages.new
    pages.define_singleton_method(:definitions) { raise "global definitions expanded" }
    pages.define_singleton_method(:contexts) { raise "global contexts expanded" }
    compiled.each { |entry| assert_equal entry, pages.definition(entry.fetch(:path)), entry.fetch(:path) }
    assert_nil pages.definition("/stations/no-such-station/hours/late-night")
    assert_nil pages.definition("/stations/esaka/genre/no-such-genre/hours/daytime")
    assert_nil pages.definition("/chains/no-such-brand")
    assert_nil pages.definition("/shops/38")
    assert pages.definition("/stations/esaka/genre/izakaya/equipment/all-you-can-drink")
  end

  test "one base returns exactly the former published links and order" do
    pages = ShopDiscoveryPages.new
    expected = pages.definitions.select { |entry| pages.decision(entry).fetch(:published) }
    assert expected.any?
    current = ShopDiscoveryPages.new
    current.define_singleton_method(:published) { raise "global published expansion" }
    %w[/areas/suita /stations/esaka /stations/esaka/genre/izakaya /areas/osaka /umeda /namba].each do |base|
      assert_equal expected.select { |entry| entry[:base] == base }, current.published_for(base), base
    end
  end

  test "prepared catalog preserves every published link and lazy related links without rebuilding definitions" do
    with_precomputed_seo_snapshot do
      prior = ShopDiscoveryPages.new
      expected = prior.definitions.select { |entry| prior.decision(entry).fetch(:published) }
      assert expected.any?
      current = ShopDiscoveryPages.new
      current.define_singleton_method(:definitions) { raise "global definitions expanded" }
      current.define_singleton_method(:contexts) { raise "global contexts expanded" }
      assert_equal expected, current.published
      expected.first(10).each do |entry|
        related = expected.select { |item| item[:path] != entry[:path] && (item[:base] == entry[:base] ||
          (item[:filter] == entry[:filter] && item[:context]["genre_key"] == entry[:context]["genre_key"])) }.first(12)
        assert_equal related, current.related_to(entry), entry.fetch(:path)
      end
      queries = []
      callback = ->(*args) { queries << args.last[:sql] unless args.last[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        current.published_for("/areas/suita")
        current.definition("/stations/esaka/genre/izakaya/equipment/all-you-can-drink")
        current.related_to(expected.first)
      end
      assert_empty queries
    end
  end

  test "direct context matches the original full context including reviewed national masters" do
    parent = AreaNode.create!(key: "lookup-city", name: "新宿区", kind: "municipality")
    station = AreaNode.create!(key: "lookup-station", name: "同名駅", kind: "station")
    [ parent, station ].each do |node|
      AreaClosure.create!(ancestor_id: node.id, descendant_id: node.id)
      Shop.approved.pluck(:id).each { |id| ShopAreaMembership.create!(shop_id: id, area_node_id: node.id, source: "manual") }
    end
    AreaClosure.create!(ancestor_id: parent.id, descendant_id: station.id)
    prior = ShopDiscoveryPages.new
    contexts = prior.contexts
    current = ShopDiscoveryPages.new
    contexts.each { |base, context| assert_equal context, current.context_for(base), base }
    assert current.context_for("/stations/station-#{station.id}/genre/izakaya")
    assert_nil current.context_for("/stations/station-#{station.id}/genre/no-such-genre")
  end

  test "live result membership rechecks do not expand national contexts" do
    rows = GeographicDirectory.new.source_rows.to_a
    with_precomputed_seo_snapshot do
      prior = ShopDiscoveryPages.new
      expected = rows.map { |row| prior.context_paths(row) }
      current = ShopDiscoveryPages.new
      current.define_singleton_method(:contexts) { raise "national contexts expanded during live membership check" }
      assert_equal expected, rows.map { |row| current.context_paths(row) }
      entry = current.definition("/areas/suita/equipment/private-room")
      assert_equal prior.scope(entry).order(:id).pluck(:id), current.scope(entry).order(:id).pluck(:id)
    end
  end

  test "master route generation scales with areas rather than shop memberships" do
    directory = Object.new
    calls = []
    directory.define_singleton_method(:master_entries) { [ { "ids" => (1..1000).to_a } ] }
    directory.define_singleton_method(:path) { |entry| calls << entry; "/areas/test-city" }
    directory.define_singleton_method(:region_key) { |_| nil }
    directory.define_singleton_method(:station_key) { |*_args| nil }
    pages = ShopDiscoveryPages.new(directory)
    [ 1, 500, 1000 ].each do |id|
      assert_equal [ "/areas/test-city" ], pages.context_paths(id: id, address: "", nearest_station: "", seo_genre_keys: [])
    end
    assert_equal 1, calls.size
  end
end
