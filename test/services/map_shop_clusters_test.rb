require "test_helper"

class MapShopClustersTest < ActiveSupport::TestCase
  test "counts and individual stores are preserved across broad levels and separated on close view" do
    shops = Array.new(100) { |i| Shop.new(id: i + 1, latitude: 34.7 + (i % 10) * 0.002, longitude: 135.5 + (i / 10) * 0.002) }
    shops << Shop.new(id: 101, latitude: 35.6, longitude: 139.7)
    [6, 10, 12, 14].each do |zoom|
      result = MapShopClusters.call(shops, zoom: zoom)
      assert_equal shops.size, result[:shops].size + result[:clusters].sum { |row| row[:count] }
      assert result[:clusters].all? { |row| row[:count] >= 2 && row[:lat].between?(row[:south], row[:north]) && row[:lng].between?(row[:west], row[:east]) }
      assert_equal result[:clusters].size, result[:clusters].map { |row| row[:id] }.uniq.size
    end
    [15, 18, nil, "invalid", "NaN"].each do |zoom|
      result = MapShopClusters.call(shops, zoom: zoom)
      assert_equal shops.map(&:id), result[:shops].map(&:id)
      assert_empty result[:clusters]
    end
    assert_empty MapShopClusters.call([], zoom: 10)[:clusters]
  end
end
