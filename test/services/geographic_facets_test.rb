require "test_helper"

class GeographicFacetsTest < ActiveSupport::TestCase
  setup do
    Shop.update_all(approved: false, on_hold: false)
    Rails.cache.clear
    @directory = GeographicDirectory.new
    @facets = GeographicFacets.new(@directory)
    @region = @directory.definition("region", "suita")
  end

  test "genre token counts match live listing queries including aliases and custom genres" do
    seed(10, genre: "その他", genre_other: "焼き鳥／居酒屋")
    seed(6, genre: "カフェ")
    seed(1, genre: "ダイニングバー")
    yakitori = @facets.definition("genre", "yakitori")
    bar = @facets.definition("genre", "bar")
    assert_equal 10, @facets.stats(@region, yakitori).fetch("count")
    assert_equal 10, @facets.scope(@region, yakitori).count
    assert_equal 0, @facets.stats(@region, bar).fetch("count"), "bar must not match dining-bar as a substring"
    assert_includes @facets.published(@region).map { |f| f.fetch("slug") }, "izakaya"
    assert_not_includes @facets.published(@region).map { |f| f.fetch("slug") }, "yakitori", "identical shop sets only publish once"
  end

  test "thin and near-duplicate subsets are not published" do
    seed(10, genre: "居酒屋")
    seed(1, genre: "カフェ")
    facet = @facets.definition("genre", "izakaya")
    assert_not @facets.decision(@region, facet).fetch(:published)
    assert_equal "/areas/suita", @facets.decision(@region, facet).fetch(:canonical)
    assert_not @facets.decision(@region, @facets.definition("genre", "cafe")).fetch(:published)
  end

  test "identical station and region subsets canonicalize to one geographic genre URL" do
    seed(10, genre: "居酒屋")
    seed(6, genre: "カフェ")
    facet = @facets.definition("genre", "izakaya")
    station = @directory.definition("station", "esaka")
    assert @facets.decision(@region, facet).fetch(:published)
    assert_not @facets.decision(station, facet).fetch(:published)
    assert_equal "/areas/suita/genre/izakaya", @facets.decision(station, facet).fetch(:canonical)
  end

  test "smoking facets honor advanced secondary conditions and restrictions without claiming current availability" do
    row = { smoking_area: "all_smoking", smoking_type: "electronic_only", smoking_unverified: false,
      smoking_area_2: "separated", smoking_type_2: "both_ok",
      smoking_condition_schedules: { "primary" => { "mode" => "custom", "hours_text" => "月〜金 15:00〜21:00" }, "secondary" => { "mode" => "business" } } }
    assert_equal %w[smoking/seat-smoking smoking/smoking-room smoking/paper], GeographicFacets.smoking_keys(row)
    assert_equal %w[smoking/seat-smoking smoking/heated-only], GeographicFacets.smoking_keys(row.merge(smoking_condition_schedules: {}))
    assert_equal ["smoking/paper"], GeographicFacets.smoking_keys(row.merge(smoking_unverified: true))
    assert_equal ["smoking/smoking-room", "smoking/paper"], GeographicFacets.smoking_keys(row.merge(smoking_condition_schedules: { "primary" => { "situation_note" => "貸切時のみ" }, "secondary" => { "mode" => "business" } }))
    assert_not_includes GeographicFacets.smoking_keys(row.merge(smoking_type_2: "unknown")), "smoking/heated-only"
  end

  test "smoking listing rechecks edits made after statistics were cached" do
    seed(10, smoking_unverified: false)
    seed(6, smoking_unverified: true)
    facet = @facets.definition("smoking", "seat-smoking")
    assert_equal 10, @facets.stats(@region, facet).fetch("count")
    assert @facets.decision(@region, facet).fetch(:published)
    Shop.where(smoking_unverified: false).update_all(smoking_area: 2)
    assert_equal 0, @facets.scope(@region, facet).count
  end

  test "live SQL fast path exactly matches classifier across enums verification and schedule forms" do
    now = Time.current
    schedules = [{}, nil, { "primary" => {} }, { "primary" => { "mode" => "business" } },
      { "primary" => { "situation_note" => "貸切時のみ" }, "secondary" => { "mode" => "business" } },
      { "primary" => { "mode" => "custom", "hours_text" => "15:00以降" }, "secondary" => { "mode" => "business" } }]
    entries = Shop.smoking_areas.values.product(Shop.smoking_types.values, [false, true], schedules).map.with_index do |(area, type, verified, schedule), i|
      { name: "全条件#{i}", address: "大阪府吹田市江坂町1-1", genre: i.even? ? "居酒屋" : "カフェ", approved: true, on_hold: false,
        smoking_area: area, smoking_type: type, smoking_unverified: verified,
        smoking_area_2: i.even? ? 0 : nil, smoking_type_2: i.even? ? 2 : nil,
        smoking_condition_schedules: schedule, created_at: now, updated_at: now }
    end
    # SQL NULL is forbidden by schema, but JSON null is a valid legacy value.
    entries.each { |row| row[:smoking_condition_schedules] = Arel.sql("'null'") if row[:smoking_condition_schedules].nil? }
    Shop.insert_all!(entries)
    base = @directory.scope(@region)
    rows = base.pluck(:id, *GeographicFacets::SMOKING_COLUMNS)
    GeographicFacets::SMOKING.each_key do |key|
      expected = rows.filter_map { |id, *values| id if GeographicFacets.smoking_keys(GeographicFacets::SMOKING_COLUMNS.zip(values).to_h).include?("smoking/#{key}") }.sort
      assert_equal expected, @facets.scope(@region, @facets.definition("smoking", key)).pluck(:id).sort, key
      compound = @facets.compound_definition("izakaya", key)
      expected_genre = expected & Shop.where(genre: "居酒屋").pluck(:id)
      assert_equal expected_genre.sort, @facets.scope(@region, compound).pluck(:id).sort, "compound #{key}"
    end
  end

  test "simple schedules stay in SQL and post-cache edits change matches immediately" do
    seed(20, smoking_unverified: false)
    facet = @facets.definition("smoking", "paper")
    projections = []
    callback = ->(_n, _s, _f, _id, payload) { projections << payload[:sql] if payload[:sql].include?("smoking_condition_schedules") && payload[:sql].start_with?("SELECT") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      assert_equal 20, @facets.scope(@region, facet).count
    end
    assert projections.any? { |sql| sql.include?("NOT (") }, "only detailed schedules should be fetched for Ruby classification"
    ids = Shop.approved.limit(2).pluck(:id)
    Shop.where(id: ids).update_all(smoking_type: 1)
    assert_equal 18, @facets.scope(@region, facet).count
    Shop.where(id: ids).update_all(smoking_condition_schedules: { "primary" => { "mode" => "business" }, "secondary" => { "mode" => "business" } }, smoking_area_2: 0, smoking_type_2: 2)
    assert_equal 20, @facets.scope(@region, facet).count
    Shop.where(id: ids).update_all(approved: false)
    assert_equal 18, @facets.scope(@region, facet).count
  end

  private

  def seed(count, **values)
    now = Time.current
    Shop.insert_all!(Array.new(count) do |i|
      { name: "条件店舗#{i}", address: "大阪府吹田市江坂町1-1", nearest_station: "江坂駅から100m",
        genre: "居酒屋", approved: true, on_hold: false, smoking_area: 1, smoking_type: 0,
        last_confirmed_on: Date.current, created_at: now, updated_at: now }.merge(values)
    end)
  end
end
