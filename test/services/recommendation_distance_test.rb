require "test_helper"

class RecommendationDistanceTest < ActiveSupport::TestCase
  test "numeric distance is bit identical to Geocoder across origins and radius boundaries" do
    random = Random.new(41)
    [ [ 34.6937, 135.5023 ], [ 0, 0 ], [ 89.9, 179.9 ], [ -35.2, -179.9 ] ].each do |origin|
      calculator = RecommendationDistance.new(*origin)
      targets = Array.new(500) { [ random.rand(-89.0..89.0), random.rand(-180.0..180.0) ] }
      targets += [ origin, [ origin[0] + 0.02698, origin[1] ], [ origin[0] + 0.04497, origin[1] ] ]
      targets.each do |target|
        expected = Geocoder::Calculations.distance_between(origin, target, units: :km)
        assert_equal expected, calculator.between(*target)
      end
    end
  end
end
