require "test_helper"
require_relative "../support/shop_discovery_navigation_helpers"

class ShopDiscoveryContentTest < ActionDispatch::IntegrationTest
  include ShopDiscoveryNavigationHelpers
  setup { seed_discovery_navigation }

  test "attribute page exposes factual comparisons metadata and relevant published articles" do
    path = "/areas/suita/equipment/all-you-can-drink"
    pages = ShopDiscoveryPages.new
    entry = pages.definition(path)
    shop = Shop.find(pages.ids(entry).first)
    visible = Article.create!(title: "この店舗の紹介", slug: "attribute-shop-guide", body: "[shop id=#{shop.id}]", published: true, published_at: 1.day.ago)
    other_shop = Shop.find_by!(name: "別地域0")
    unrelated = Article.create!(title: "別地域のみの紹介", slug: "unrelated-shop-guide", body: "[shop id=#{other_shop.id}]", published: true, published_at: 1.day.ago)
    get path
    assert_response :success
    assert_select "meta[name='description'][content*='14件掲載']"
    assert_select ".geo-comparison caption", text: "喫煙条件・予算・営業時間・設備の登録情報"
    assert_select ".geo-comparison tbody tr", count: 10
    assert_select ".geo-articles a[href='#{article_path(visible)}']"
    assert_select ".geo-articles a[href='#{article_path(unrelated)}']", count: 0
    assert_select ".geo-context a[href*='osaka-kita']", count: 0
    assert_select ".geo-context a[href='/areas/suita']"
    assert_select "link[rel='canonical'][href='https://suelog.jp#{path}']"
    shop.update_columns(all_you_can_drink_type: 1)
    get path
    assert_select "meta[name='description'][content*='13件掲載']"
    assert_select ".geo-articles a[href='#{article_path(visible)}']", count: 0
  end
  test "genre and smoking navigation keep the other selected condition" do
    ids = Shop.approved.where(genre: "居酒屋", address: "大阪府吹田市江坂町1-1").order(:id).offset(6).limit(10).pluck(:id)
    Shop.where(id: ids).update_all(smoking_area: 0)
    Rails.cache.clear
    target = "/areas/suita/genre/izakaya/smoking/seat-smoking"
    get "/areas/suita/genre/izakaya"
    assert_select ".geo-context a[href='#{target}']"
    assert_select ".geo-context a[href='/areas/suita/smoking/seat-smoking']", count: 0
    get "/areas/suita/smoking/seat-smoking"
    assert_select ".geo-context a[href='#{target}']"
    assert_select ".geo-context a[href='/areas/suita/genre/izakaya']", count: 0
  end
end
