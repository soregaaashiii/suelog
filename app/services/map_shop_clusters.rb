# Group only broad views before generating expensive per-shop links and badges.
# Every filtered shop contributes once; zooming in returns its individual data.
class MapShopClusters
  def self.call(shops, zoom:)
    level = Float(zoom, exception: false)
    return { shops: shops, clusters: [] } unless level&.finite? && level < 15

    level = level.floor.clamp(0, 14)
    scale = 256.0 * (2**level)
    groups = shops.group_by do |shop|
      lat = shop.latitude.to_f.clamp(-85.05112878, 85.05112878) * Math::PI / 180
      x = (shop.longitude.to_f + 180) / 360 * scale
      y = (1 - Math.log(Math.tan(lat) + 1 / Math.cos(lat)) / Math::PI) / 2 * scale
      [(x / 80).floor, (y / 80).floor]
    end
    individuals, clusters = [], []
    groups.each do |cell, members|
      if members.one?
        individuals << members.first
        next
      end
      latitudes = members.map { |shop| shop.latitude.to_f }
      longitudes = members.map { |shop| shop.longitude.to_f }
      clusters << { id: "#{level}:#{cell.join(':')}", count: members.size,
        lat: latitudes.sum / members.size, lng: longitudes.sum / members.size,
        south: latitudes.min, north: latitudes.max, west: longitudes.min, east: longitudes.max }
    end
    { shops: individuals, clusters: clusters }
  end
end
