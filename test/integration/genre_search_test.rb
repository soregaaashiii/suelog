require "test_helper"
require_relative "../support/genre_catalog_fixture"
require_relative "../support/area_catalog_fixture"
class GenreSearchTest < ActionDispatch::IntegrationTest
  include GenreCatalogFixture
  include AreaCatalogFixture
  UA = { "User-Agent" => "Mozilla/5.0 Chrome/138 Safari/537.36" }.freeze
  setup do
    setup_area_catalog
    setup_genre_catalog
    @shop = genre_shop("焼き鳥対象", genre: "焼鳥", genre_other: "やきとり、焼き鳥")
    @other = genre_shop("カフェ対象", genre: "カフェ")
  end
  teardown { Genres::Indexer.clear_cache!; Areas::Indexer.clear_cache! }
  test "one compact genre input replaces dropdown without changing smoking or area fields" do
    get root_path, headers: UA
    assert_response :success
    assert_select 'button[data-genre-picker-target="trigger"]', count: 1, text: /ジャンルを選ぶ/
    assert_select 'select[name="genre"]', count: 0
    assert_select 'button[data-area-picker-target="trigger"]', count: 1
    assert_select 'select[name="smoking_area"]', count: 1
    assert_select 'select[name="smoking_type"]', count: 1
    assert_not_includes response.body, "category:drinks"
  end
  test "all levels combine other conditions without duplicate shops and URLs are noindex" do
    [category("drinks"), category("japanese"), genre_named("焼き鳥")].each do |node|
      get root_path, params: { genre_id: node.id, area_id: @kita.id, q: "焼き鳥対象", smoking_area: "all_smoking", smoking_type: "both_ok", sort: "newest" }, headers: UA
      assert_response :success
      assert_select '.shop-card', count: 1
      assert_select '.shop-card', text: /焼き鳥対象/
      assert_select 'meta[name="robots"][content="noindex,follow"]'
      assert_select "input[name='genre_id'][value='#{node.id}']"
      assert_select 'input[name="sort"][value="newest"]'
    end
    get root_path, params: { genre_id: "999999" }, headers: UA
    assert_response :not_found
  end
  test "API paths reach same canonical genre and exclude empty categories" do
    get genre_choices_path, headers: UA
    assert_response :success
    refute_includes response.parsed_body['children'].map { |r| r['id'] }, category('noodles').id
    assert response.parsed_body['popular'].any?
    %w[drinks japanese meat].each do |key|
      get genre_choices_path, params: { parent: category(key).id }, headers: UA
      assert_includes response.parsed_body['children'].map { |r| r['id'] }, genre_named('焼き鳥').id
    end
    get genre_choices_path, params: { q: "やきとり" }, headers: UA
    assert_equal [genre_named('焼き鳥').id], response.parsed_body['results'].map { |r| r['id'] }
    get genre_choices_path, params: { parent: genre_named('焼き鳥').id, trail: category('meat').id }, headers: UA
    assert_equal [category('meat').id, genre_named('焼き鳥').id], response.parsed_body['breadcrumbs'].map { |r| r['id'] }
  end
  test "old query and SEO route continue working and show selected genre" do
    get root_path, params: { genre: "焼鳥" }, headers: UA
    assert_response :success
    assert_select '.shop-card', count: 1
    assert_select '[data-genre-picker-target="trigger"]', text: /焼き鳥/
    genre_shop("梅田居酒屋", genre: "居酒屋")
    get umeda_genre_path("izakaya"), headers: UA
    assert_response :success
    assert_select 'link[rel="canonical"]' do |tags|
      assert_equal umeda_genre_path("izakaya"), URI.parse(tags.first["href"]).path
    end
    get geographic_region_path("osaka-kita"), headers: UA
    assert_response :success
  end
  def admin_headers
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    UA.merge("HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(config[1], config[2]))
  end
  test "admin audits all genres and can reclassify Other while retaining source and alias uniqueness" do
    shop = genre_shop("未知", genre: "その他", genre_other: "独特な業態", approved: false)
    get audit_admin_genre_nodes_path, headers: admin_headers
    assert_response :success
    assert_equal 100.0, response.parsed_body['classification_rate']
    assert_equal [], response.parsed_body['missing']
    assert response.parsed_body['taxonomy'].any? { |r| r['name'] == '独特な業態' && r['other'] }
    node = genre_named('独特な業態')
    patch admin_genre_node_path(node), params: { genre_node: { name: '独特な業態（確認済み）', category: '0', active: '1', needs_review: '0', popular: '1', priority: 500, parent_ids: [category('casual').id, category('drinks').id], aliases_text: '独特な業態' } }, headers: admin_headers
    assert_response :redirect
    assert_equal [category('casual').id, category('drinks').id].sort, node.parents.ids.sort
    assert_equal '独特な業態', shop.reload.genre_other
    assert_equal node.id, genre_named('独特な業態').id
    get admin_genre_nodes_path(review: 1), headers: admin_headers
    assert_response :success
    patch admin_genre_node_path(category('drinks')), params: { genre_node: { name: '居酒屋・飲み屋', category: '1', active: '1', parent_ids: [node.id] } }, headers: admin_headers
    assert_response :unprocessable_entity
    assert_empty category('drinks').parents
    post admin_genre_nodes_path, params: { genre_node: { name: '重複別名', category: '0', parent_ids: [category('cafe').id], aliases_text: 'カフェ' } }, headers: admin_headers
    assert_response :unprocessable_entity
  end
  test "map uses same genre IDs while retaining bounded viewport and legacy query support" do
    [@shop, @other].each { |shop| shop.update_columns(latitude: 34.705, longitude: 135.495) }
    bounds = { south: 34.70, west: 135.49, north: 34.71, east: 135.50 }
    get map_path, headers: UA
    assert_response :success
    assert_select '[data-genre-picker-target="trigger"]', count: 1
    assert_select 'select#map-genre', count: 0
    get map_path(format: :json), params: bounds.merge(genre_id: category('meat').id, area_id: @kita.id, smoking_type: 'both_ok'), headers: UA
    assert_response :success
    assert_equal [@shop.id], response.parsed_body['shops'].map { |r| r['id'] }
    get map_path(format: :json), params: bounds.merge(genre: 'カフェ'), headers: UA
    assert_equal [@other.id], response.parsed_body['shops'].map { |r| r['id'] }
    get map_path(format: :json), params: bounds.merge(genre_id: '999999'), headers: UA
    assert_response :not_found
  end

  test "legacy alias URLs have the same direct genre results in listing and map" do
    @shop.update_columns(latitude: 34.705, longitude: 135.495)
    %w[焼鳥 焼き鳥 やきとり].each do |label|
      get root_path, params: { genre: label }, headers: UA
      assert_response :success
      assert_select '.shop-card', count: 1, text: /焼き鳥対象/
      get map_path(format: :json), params: { genre: label, south: 34.70, west: 135.49, north: 34.71, east: 135.50 }, headers: UA
      assert_equal [@shop.id], response.parsed_body['shops'].map { |r| r['id'] }
    end
    ramen = genre_shop("ラーメン対象", genre: "ラーメン")
    chinese = genre_shop("中華対象", genre: "中華")
    get root_path, params: { genre: "中華" }, headers: UA
    assert_select '.shop-card', count: 1, text: /中華対象/
    get root_path, params: { genre_id: category('chinese').id }, headers: UA
    assert_select '.shop-card', count: 2
  end

end
