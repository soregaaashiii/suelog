require "test_helper"
require_relative "../support/area_catalog_fixture"
class AreaSearchTest < ActionDispatch::IntegrationTest
  include AreaCatalogFixture
  UA = { "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }.freeze
  setup do
    setup_area_catalog
    @shop = area_shop("小岩の対象店", address: "東京都江戸川区南小岩1-1", station: "小岩駅から100m")
    @other = area_shop("大阪の別店舗", address: "大阪府大阪市北区梅田1-1", station: "東梅田駅", genre: "居酒屋")
  end
  teardown { Areas::Indexer.clear_cache! }
  test "initial HTML is one compact empty area field and never embeds the whole catalog" do
    get root_path, headers: UA
    assert_response :success
    assert_select 'button[data-area-picker-target="trigger"]', count: 1, text: /エリア・駅を選ぶ/
    assert_select 'input[type="hidden"][name="area_id"][value]', count: 0
    assert_select 'input[type="text"][name="station"]', count: 1 # noscript fallback only
    assert_not_includes response.body, 'data-area-autocomplete-items-value'
    assert_not_includes response.body, "municipality:東京都:江戸川区"
  end
  test "lazy choices exclude empty areas and accept direct station lookup" do
    get area_choices_path, headers: UA
    assert_response :success
    assert_equal [@region.id], response.parsed_body["children"].map { |row| row["id"] }
    assert response.parsed_body["popular"].any? { |row| row["id"] == @umeda.id }
    get area_choices_path, params: { parent: @osaka.id }, headers: UA
    assert_equal [@kita.id], response.parsed_body["children"].map { |row| row["id"] }
    get area_choices_path, params: { q: "小岩" }, headers: UA
    assert_equal "小岩駅", response.parsed_body["results"].first["name"]
    get area_choices_path, params: { ids: "#{@edogawa.id},#{@suita.id}" }, headers: UA
    assert_equal [@edogawa.id], response.parsed_body["results"].map { |row| row["id"] }
  end
  test "all hierarchy levels filter descendants and combine existing keyword genre and smoking conditions" do
    [@region, @tokyo, @edogawa].each do |node|
      get root_path, params: { area_id: node.id, q: "小岩", genre: "カフェ", smoking_area: "all_smoking", smoking_type: "both_ok", sort: "newest" }, headers: UA
      assert_response :success
      assert_select ".shop-card", count: 1
      assert_select ".shop-card", text: /小岩の対象店/
      assert_select 'meta[name="robots"][content="noindex,follow"]'
      assert_select "input[name='area_id'][value='#{node.id}']"
      assert_select 'input[name="sort"][value="newest"]'
      assert_select 'select[name="genre"] option[selected]', text: "カフェ"
    end
    get root_path, params: { area_id: @tokyo.id }, headers: UA
    assert_select ".shop-card", count: 1
    get root_path, params: { area_id: "99999999" }, headers: UA
    assert_response :not_found
  end
  test "existing station parameter and SEO paths retain their behavior and default context" do
    get root_path, params: { station: "小岩" }, headers: UA
    assert_select 'input[type="hidden"][name="station"][value="小岩"]'
    assert_select ".shop-card", count: 1
    @kita.update!(legacy_key: "geo:region:osaka-kita")
    get geographic_region_path("osaka-kita"), headers: UA
    assert_response :success
    assert_select 'button[data-area-picker-target="trigger"]', text: /大阪市北区/
    assert_select 'input[name="area_id"][value]', count: 0
    assert_select "link[rel='canonical'][href='https://suelog.jp/areas/osaka-kita']"
    get umeda_path, headers: UA
    assert_response :success
    assert_select 'button[data-area-picker-target="trigger"]', text: /梅田・大阪駅周辺/
  end
  test "administrators can add edit and manually assign cross region areas with cycle protection" do
    config = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    headers = UA.merge("HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(config[1], config[2]))
    post admin_area_nodes_path, params: { area_node: { name: "境界の主要エリア", kind: "major", active: "1", priority: 50,
      parent_ids: [@edogawa.id, @kita.id], manual_shop_ids: @shop.id.to_s, aliases_text: "別名", prefecture: "", municipalities_text: "" } }, headers: headers
    assert_response :redirect
    node = AreaNode.find_by!(name: "境界の主要エリア")
    assert_equal [@edogawa.id, @kita.id].sort, node.parents.ids.sort
    assert_equal [@shop.id], node.shop_scope.pluck(:id)
    get admin_area_nodes_path, headers: headers
    assert_response :success
    get edit_admin_area_node_path(node), headers: headers
    assert_response :success
    assert_select 'select[name="area_node[parent_ids][]"]', count: 0
    get admin_area_nodes_path(format: :json), params: { q: "江戸川" }, headers: headers
    assert_includes response.parsed_body.map { |row| row["id"] }, @edogawa.id
    assert_operator response.parsed_body.length, :<=, 30
    assert response.parsed_body.all? { |row| row["label"].include?("江戸川") }
    patch admin_area_node_path(@region), params: { area_node: { name: @region.name, kind: "region", active: "1", priority: 0, parent_ids: [node.id] } }, headers: headers
    assert_response :unprocessable_entity
    assert_equal [], @region.reload.parents.ids
  end
  test "breadcrumbs preserve the chosen path to cross boundary areas" do
    shared = area_node("manual:boundary", "境界エリア", "major")
    Areas::Graph.attach(@kita, shared); Areas::Graph.attach(@edogawa, shared)
    ShopAreaMembership.create!(shop: @shop, area_node: shared, source: "manual")
    get area_choices_path, params: { parent: shared.id, trail: [@region.id, @tokyo.id, @edogawa.id].join(",") }, headers: UA
    assert_equal [@region.id, @tokyo.id, @edogawa.id, shared.id], response.parsed_body["breadcrumbs"].map { |row| row["id"] }
    get area_choices_path, params: { parent: shared.id, trail: [@suita.id].join(",") }, headers: UA
    refute_includes response.parsed_body["breadcrumbs"].map { |row| row["id"] }, @suita.id
  end

end
