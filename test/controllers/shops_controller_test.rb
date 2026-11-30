require "test_helper"
class ShopsControllerTest < ActionDispatch::IntegrationTest
  test "legacy shops index redirects permanently to public search" do
    get "/shops"
    assert_response :moved_permanently
    assert_redirected_to "/"
  end
  test "detail renders without fetching import source or normalized search documents" do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    shop = Shop.create!(name: "軽量表示確認", address: "大阪府大阪市北区梅田1-1", approved: true, nearest_station: "大阪駅", genre: "カフェ", last_confirmed_on: Date.current,
      raw_import_text: "非表示原文" * 10000, smoking_area: :all_smoking, smoking_type: :both_ok)
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] }, "sql.active_record") do
      get shop_path(shop), headers: { "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }
    end
    assert_response :success
    assert_includes response.body, "軽量表示確認"
    selects = queries.select { |sql| sql.match?(/SELECT .*FROM "shops"/m) }
    assert selects.any?
    selects.each do |sql|
      refute_match(/SELECT "shops"\.\*/, sql)
      refute_match(/"shops"\."raw_import_text"/, sql)
    end
  end
end
