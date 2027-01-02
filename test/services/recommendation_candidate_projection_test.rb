require "test_helper"

class RecommendationCandidateProjectionTest < ActiveSupport::TestCase
  Origin = Struct.new(:genre, :genre_other, :smoking_area)

  def postgres_connection
    connection = Object.new
    connection.define_singleton_method(:adapter_name) { "PostgreSQL" }
    connection.define_singleton_method(:quote) { |value| "'#{value.gsub("'", "''")}'" }
    connection
  end

  test "other adapters retain the original scalar projection" do
    columns = RecommendationCandidateProjection.columns_for(Origin.new("バー", nil, "unknown"), connection: Shop.connection)
    if Shop.connection.adapter_name == "PostgreSQL"
      assert columns.any? { |value| value.to_s.include?("EXTRACT(EPOCH") }
    else
      assert_same RecommendationCandidateProjection::LEGACY, columns
    end
  end

  test "postgres projects quoted match flags and a numeric timestamp without changing the source scope" do
    columns = RecommendationCandidateProjection.columns_for(Origin.new(" バー' OR TRUE -- ", "パブ", "all_smoking"), connection: postgres_connection)
    assert_equal 7, columns.size
    assert_includes columns.map(&:to_s), "EXTRACT(EPOCH FROM shops.created_at)::double precision AS created_at"
    assert_equal "COALESCE((shops.genre = 'バー'' OR TRUE --' OR shops.genre_other = 'パブ'), FALSE) AS genre_matches", columns[1].to_s
    assert_equal "COALESCE(shops.smoking_area = #{Shop.smoking_areas.fetch('all_smoking')}, FALSE) AS smoking_matches", columns[2].to_s
    refute columns.any? { |value| value.to_s.match?(/LIMIT|ORDER BY|opening_hours_json/) }
  end

  test "blank genres and unrestricted smoking retain existing match semantics" do
    [ nil, "", "unknown" ].each do |smoking|
      columns = RecommendationCandidateProjection.columns_for(Origin.new(nil, "  ", smoking), connection: postgres_connection)
      assert_equal "FALSE AS genre_matches", columns[1].to_s
      assert_equal "TRUE AS smoking_matches", columns[2].to_s
    end
  end

  test "typed match flags need no genre strings and preserve false results" do
    controller = ShopsController.new
    columns = %w[id genre_matches smoking_matches last_confirmed_on created_at latitude longitude].each_with_index.to_h.freeze
    [ true, false ].each do |flag|
      row = ShopsController::GeocodedRecommendationRow.new([ 1, flag, flag, nil, 1_799_000_000.123456, 34.6, 135.5 ], 0.1, columns)
      assert_equal flag, controller.send(:recommendation_genre_matches?, row, "バー", "パブ")
      assert_equal flag, controller.send(:recommendation_smoking_matches?, row, Origin.new("バー", nil, "all_smoking"))
    end
  end

  test "numeric instants preserve complete second and subsecond ranking including ties" do
    controller = ShopsController.new
    random = Random.new(88)
    text_rows = Array.new(2000) do |index|
      stamp = Time.utc(2026, 12, 30) + random.rand(200) + Rational(random.rand(4), 1_000_000)
      { "id" => index, "distance" => (index % 3).to_f, "last_confirmed_on" => nil,
        "created_at" => stamp.strftime("%Y-%m-%d %H:%M:%S.%6N") }
    end.shuffle(random: random)
    typed_rows = text_rows.map { |row| row.merge("created_at" => Time.strptime(row.fetch("created_at") + " +0000", "%Y-%m-%d %H:%M:%S.%N %z").to_f) }
    Time.use_zone("Tokyo") do
      old = text_rows.sort_by { |row| controller.send(:popular_geocoded_sort_key, row, {}) }.map { |row| row.fetch("id") }
      typed = typed_rows.sort_by { |row| controller.send(:popular_geocoded_sort_key, row, {}) }.map { |row| row.fetch("id") }
      assert_equal old, typed
      old_seconds = text_rows.sort_by { |row| -controller.send(:recommendation_created_at_second, row.fetch("created_at")) }.map { |row| row.fetch("id") }
      typed_seconds = typed_rows.sort_by { |row| -controller.send(:recommendation_created_at_second, row.fetch("created_at")) }.map { |row| row.fetch("id") }
      assert_equal old_seconds, typed_seconds
    end
  end
end
