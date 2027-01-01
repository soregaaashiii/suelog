# frozen_string_literal: true

# The same Geocoder haversine formula and operation order, with the origin
# converted once. Both arguments already came from numeric database columns.
class RecommendationDistance
  def initialize(latitude, longitude)
    @latitude = latitude.to_f * (Math::PI / 180)
    @longitude = longitude.to_f * (Math::PI / 180)
    @cosine = Math.cos(@latitude)
    @radius = Geocoder::Calculations.earth_radius(:km)
  end

  def between(latitude, longitude)
    latitude = latitude.to_f * (Math::PI / 180)
    longitude = longitude.to_f * (Math::PI / 180)
    a = Math.sin((latitude - @latitude) / 2)**2 +
      @cosine * Math.sin((longitude - @longitude) / 2)**2 * Math.cos(latitude)
    2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a)) * @radius
  end
end
