require "test_helper"
require_relative "../support/area_catalog_fixture"

class AreaSearchPerformanceTest < ActionDispatch::IntegrationTest
  include AreaCatalogFixture
  setup do
    setup_area_catalog
    @shop = area_shop("候補計測", address: "東京都江戸川区南小岩1-1", station: "小岩駅")
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end
  teardown do
    Rails.cache = @original_cache
    Areas::Indexer.clear_cache!
  end

  def measured_request(params)
    queries = []
    ActiveRecord::Base.uncached do
      ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] unless args.last[:name] == "SCHEMA" }, "sql.active_record") do
        get area_choices_path, params: params
      end
    end
    assert_response :success
    [ response.parsed_body, queries ]
  end

  test "repeated roots searches child areas and recent choices reuse results without membership aggregation" do
    [ {}, { q: "小岩" }, { parent: @edogawa.id }, { ids: @edogawa.id.to_s } ].each do |params|
      first, cold = measured_request(params)
      second, warm = measured_request(params)
      assert_equal first, second
      assert cold.any? { |sql| sql.include?("shop_area_memberships") }, params.inspect
      assert warm.none? { |sql| sql.include?("shop_area_memberships") }, params.inspect
      puts "AREA_CHOICES_PROFILE params=#{params.keys.join(',').presence || 'root'} cold_queries=#{cold.length} warm_queries=#{warm.length}"
    end
  end

  test "cached data expires and browser caching never extends its original freshness window" do
    travel_to Time.current.change(usec: 0) do
      first, = measured_request(q: "小岩")
      assert_equal 1, first.fetch("results").sole.fetch("count")
      @shop.update!(approved: false)
      travel 20.seconds
      cached, = measured_request(q: "小岩")
      assert_equal first, cached
      assert_operator response.headers["Cache-Control"][/max-age=(\d+)/, 1].to_i, :<=, 10
      travel 11.seconds
      fresh, = measured_request(q: "小岩")
      assert_empty fresh.fetch("results")
    end
  end

  test "different breadcrumb paths and search queries never share the wrong cached response" do
    other = area_node("detail:second-parent", "別の親", "major")
    Areas::Graph.attach(@tokyo, other)
    Areas::Graph.attach(other, @edogawa)
    first, = measured_request(parent: @edogawa.id, trail: "#{@region.id},#{@tokyo.id}")
    second, = measured_request(parent: @edogawa.id, trail: "#{@region.id},#{@tokyo.id},#{other.id}")
    assert_not_equal first.fetch("breadcrumbs"), second.fetch("breadcrumbs")
    missing, = measured_request(q: "存在しない駅")
    assert_empty missing.fetch("results")
    found, = measured_request(q: "小岩")
    assert_equal "小岩駅", found.fetch("results").sole.fetch("name")
  end

  test "one aggregation supplies current and child counts across alternate breadcrumbs" do
    first, queries = measured_request(parent: @edogawa.id)
    aggregations = queries.grep(/COUNT\(DISTINCT.*shop_id/i)
    assert_equal 1, aggregations.length
    assert_equal 1, first.fetch("current").fetch("count")
    assert_equal 1, first.fetch("children").sole.fetch("count")
    second, queries = measured_request(parent: @edogawa.id, trail: "#{@region.id},#{@tokyo.id}")
    assert_equal first, second
    assert_empty queries.grep(/COUNT\(DISTINCT.*shop_id/i)
  end

  test "registration and public root share popular aggregation without extending stale counts" do
    travel_to Time.current.change(usec: 0) do
      first, = measured_request({})
      travel 20.seconds
      second, queries = measured_request(registration: "1")
      assert_equal first.fetch("popular"), second.fetch("popular")
      assert_empty queries.grep(/COUNT\(DISTINCT.*shop_id/i)
      assert_operator response.headers["Cache-Control"][/max-age=(\d+)/, 1].to_i, :<=, 10
      @shop.update!(approved: false)
      travel 11.seconds
      fresh, = measured_request(registration: "1")
      assert_empty fresh.fetch("popular")
    end
  end
end
