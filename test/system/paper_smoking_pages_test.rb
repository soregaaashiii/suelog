require "application_system_test_case"

class PaperSmokingPagesSystemTest < ApplicationSystemTestCase
  test "paper pages are linked from area pages and retain responsive cards" do
    Shop.update_all(approved: false, on_hold: false)
    Article.update_all(published: false)
    Rails.cache.clear
    now = Time.current
    Shop.insert_all!((0...20).map do |i|
      { name: "梅田の喫煙条件#{i}", area: '梅田', address: '大阪府大阪市北区梅田1-1', nearest_station: '大阪駅から100m', genre: 'カフェ',
        approved: true, on_hold: false, smoking_unverified: false, smoking_area: 1, smoking_type: i < 15 ? 0 : 1,
        last_confirmed_on: Date.current, created_at: now, updated_at: now }
    end)
    Shop.insert_all!([{ name: '別地域の紙タバコ店', address: '大阪府吹田市江坂町1-1', nearest_station: '江坂駅から100m', genre: 'バー', approved: true, on_hold: false,
      smoking_unverified: false, smoking_area: 0, smoking_type: 2, last_confirmed_on: Date.current, created_at: now, updated_at: now }])
    [1280, 390].each do |width|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 900, deviceScaleFactor: 1, mobile: width < 640)
      visit '/umeda'
      find(".geo-context a[href='/umeda/smoking/paper']").click
      assert_current_path '/umeda/smoking/paper'
      assert_selector 'h1', text: '梅田の紙タバコが吸える店'
      assert_selector '.shop-card', count: 15
      assert_no_selector '.shop-card__titleLink', text: '梅田の喫煙条件19'
      assert_selector '.geo-context', text: '曜日・時間の制限'
      assert page.evaluate_script('document.documentElement.scrollWidth <= window.innerWidth')
      page.driver.browser.execute_async_script("const done=arguments[0]; document.documentElement.style.scrollBehavior='auto'; document.querySelector('.geo-context').scrollIntoView(); requestAnimationFrame(() => requestAnimationFrame(done));")
      page.save_screenshot(Rails.root.join("tmp/paper-smoking-#{width}.png"))
    end
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end
end
