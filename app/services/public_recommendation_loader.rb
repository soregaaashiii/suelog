# frozen_string_literal: true

# Hydrate the three independently ranked recommendation lists in one current
# database read. Each list keeps its own order, radius and optional click alias.
class PublicRecommendationLoader
  Request = Struct.new(:ids, :radius_km, :click_counts, keyword_init: true)

  def initialize(origin)
    @origin = origin
  end

  def request(ranked, radius_km:, click_counts: nil)
    Request.new(ids: ranked.map(&:id), radius_km: radius_km, click_counts: click_counts)
  end

  def load(requests)
    pending = requests.grep(Request)
    ids = pending.flat_map(&:ids).uniq
    return requests.map { [] } if ids.empty?
    scope = Shop.where(id: ids).select(*Shop.public_display_columns)
    radius = pending.filter_map(&:radius_km).max
    if radius
      scope = scope.near([@origin.latitude, @origin.longitude], radius, units: :km, select: Shop.public_display_columns.join(", "))
    end
    result = Shop.connection.select_all(scope.to_sql)
    # Match ActiveRecord's normal SQL loading: database column types must not
    # override model enum/serialized types. Only computed aliases need extras.
    extra_types = result.column_types.reject { |name, _type| Shop.attribute_types.key?(name) }
    indexed = result.index_by { |row| row.fetch("id") }
    requests.map do |request|
      next request unless request.is_a?(Request)
      request.ids.filter_map do |id|
        row = indexed[id]
        next unless row
        next if request.radius_km && row.fetch("distance").to_f > request.radius_km
        attributes = row.dup
        attributes["clicks_count"] = request.click_counts.fetch(id, 0) if request.click_counts.present?
        Shop.instantiate(attributes, extra_types)
      end
    end
  end
end
