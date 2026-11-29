require "test_helper"

class PaperSmokingPagesTest < ActionDispatch::IntegrationTest
  setup do
    Shop.update_all(approved: false, on_hold: false)
    Article.update_all(published: false)
    Rails.cache.clear
    now = Time.current
    Shop.insert_all!((0...20).map do |i|
      { name: "紙対応テスト#{i}", area: '難波', address: '大阪府大阪市中央区難波1-1', nearest_station: '長堀橋駅から100m', genre: '居酒屋',
        approved: true, on_hold: false, smoking_unverified: false, smoking_area: 1, smoking_type: i < 10 ? 0 : (i < 15 ? 2 : 1),
        created_at: now, updated_at: now, last_confirmed_on: Date.current }
    end)
    Shop.insert_all!([{ name: '別地域の紙タバコ店', area: '梅田', address: '大阪府大阪市北区梅田1-1', nearest_station: '大阪駅から100m', genre: 'バー', approved: true, on_hold: false, smoking_unverified: false, smoking_area: 0, smoking_type: 2, created_at: now, updated_at: now, last_confirmed_on: Date.current }])
  end

  test "paper pages include both-ok and paper-only but not heated-only across market municipality and station" do
    %w[/namba/smoking/paper /areas/osaka/smoking/paper /areas/osaka-chuo/smoking/paper /stations/nagahoribashi/smoking/paper].each do |path|
      get path
      assert_response :success
      assert_select 'h1', text: /紙タバコが吸える店/
      assert_select '.result-hit-text', text: path == '/areas/osaka/smoking/paper' ? '16件ヒット' : '15件ヒット'
      assert_select '.shop-card__titleLink', text: '紙対応テスト0'
      assert_select '.shop-card__titleLink', text: '紙対応テスト10'
      assert_select '.shop-card__titleLink', text: '紙対応テスト19', count: 0
      assert GeographicPageMetadata.definition(path)
    end
    get '/areas/osaka-chuo/smoking/paper'
    assert_select "meta[name='robots'][content='index,follow']"
    get '/sitemaps/geographic-facets.xml'
    assert_includes response.body, 'https://suelog.jp/areas/osaka-chuo/smoking/paper'
    get '/sitemaps/pages.xml'
    assert_includes response.body, 'https://suelog.jp/namba/smoking/paper'
    get '/areas/osaka-chuo'
    assert_select "a[href='/areas/osaka-chuo/smoking/paper']"
    get '/areas'
    assert_select "a[href='/namba/smoking/paper']"
  end

  test "current moderation and type changes are rechecked after counts are cached" do
    get '/namba/smoking/paper'
    assert_select '.result-hit-text', text: '15件ヒット'
    Shop.where(name: '紙対応テスト0').update_all(smoking_unverified: true)
    Shop.where(name: '紙対応テスト1').update_all(smoking_type: 1)
    Shop.where(name: '紙対応テスト2').update_all(on_hold: true)
    %w[/namba/smoking/paper /areas/osaka-chuo/smoking/paper].each do |path|
      get path
      assert_select '.result-hit-text', text: '13件ヒット'
      assert_select '.shop-card__titleLink', text: '紙対応テスト0'
    end
    Shop.where(smoking_type: 2).update_all(smoking_type: 1)
    get '/namba/smoking/paper'
    assert_select "meta[name='robots'][content='noindex,follow']"
  end

  test "paper classification respects secondary schedules known locations and exceptional situations" do
    row = { smoking_unverified: false, smoking_area: 'all_smoking', smoking_type: 'electronic_only', smoking_area_2: 'separated', smoking_type_2: 'both_ok', smoking_condition_schedules: {} }
    assert_not_includes GeographicFacets.smoking_keys(row), 'smoking/paper'
    advanced = row.merge(smoking_condition_schedules: { 'secondary' => { 'mode' => 'custom', 'hours_text' => '月〜金 17:00〜23:00' } })
    assert_includes GeographicFacets.smoking_keys(advanced), 'smoking/paper'
    assert_includes GeographicFacets.smoking_keys(advanced.merge(smoking_unverified: true)), 'smoking/paper'
    assert_not_includes GeographicFacets.smoking_keys(advanced.merge(smoking_area_2: 'unknown')), 'smoking/paper'
    assert_not_includes GeographicFacets.smoking_keys(advanced.merge(smoking_type_2: 'unknown')), 'smoking/paper'
    assert_not_includes GeographicFacets.smoking_keys(advanced.merge(smoking_condition_schedules: { 'secondary' => { 'mode' => 'business', 'situation_note' => '貸切時のみ' } })), 'smoking/paper'
  end
end
