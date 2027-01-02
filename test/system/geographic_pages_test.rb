require "application_system_test_case"

class GeographicPagesTest < ApplicationSystemTestCase
  setup do
    Shop.update_all(approved: false, on_hold: false)
    Article.update_all(published: false)
    Rails.cache.clear
    now = Time.current
    Shop.insert_all!(Array.new(12) do |i|
      { name: "江坂の店舗#{i}", address: "大阪府吹田市江坂町1-#{i}", nearest_station: "江坂駅から#{100 + i}m",
        genre: "居酒屋", approved: true, on_hold: false, rejected: false, smoking_area: 1, smoking_type: 0,
        last_confirmed_on: Date.current, created_at: now, updated_at: now }
    end)
  end

  test "navigate hub region and station on desktop and mobile without horizontal overflow" do
    visit "/areas"
    assert_selector "h1", text: "地域・駅から喫煙できる店を探す"
    page.save_screenshot(Rails.root.join("tmp/geography-hub.png"))
    click_link "吹田市"
    assert_selector "h1", text: "吹田市で喫煙できる店"
    assert_selector ".geo-context", text: "掲載店舗は12件"
    assert_selector ".shop-card__titleLink", count: 12
    page.execute_script("document.querySelector('.geo-context').scrollIntoView()")
    page.save_screenshot(Rails.root.join("tmp/geography-desktop.png"))
    find('.geo-context a[href="/stations/esaka"]').click
    assert_selector "h1", text: "江坂駅周辺で喫煙できる店"
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    page.execute_script("document.querySelector('.geo-context').scrollIntoView()")
    page.save_screenshot(Rails.root.join("tmp/geography-mobile.png"))
    find('.geo-context a[href="/areas/suita"]').click
    assert_selector "h1", text: "吹田市で喫煙できる店"
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
  test "navigate genre and smoking facets on desktop and mobile" do
    Shop.update_all(smoking_unverified: false)
    now = Time.current
    Shop.insert_all!(Array.new(6) do |i|
      { name: "江坂カフェ#{i}", address: "大阪府吹田市江坂町2-#{i}", nearest_station: "江坂駅から200m",
        genre: "カフェ", approved: true, on_hold: false, smoking_area: i < 3 ? 1 : 0, smoking_type: 0,
        smoking_unverified: false, last_confirmed_on: Date.current, created_at: now, updated_at: now }
    end)
    visit "/areas/suita"
    find('.geo-context a[href="/areas/suita/genre/izakaya"]').click
    assert_selector "h1", text: "吹田市で喫煙できる居酒屋"
    assert_selector ".shop-card__titleLink", count: 12
    page.execute_script("document.querySelector('.geo-context').scrollIntoView()")
    page.save_screenshot(Rails.root.join("tmp/geographic-facet-desktop.png"))
    find('.geo-breadcrumb a[href="/areas/suita"]').click
    find('.geo-context a[href="/areas/suita/smoking/seat-smoking"]').click
    assert_selector "h1", text: "吹田市の席で喫煙可の店"
    assert_selector ".shop-card__titleLink", count: 15
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    page.execute_script("document.querySelector('.geo-context').scrollIntoView()")
    page.save_screenshot(Rails.root.join("tmp/geographic-facet-mobile.png"))
    find(".shop-card__mediaLink", text: "\u6C5F\u5742\u306E\u5E97\u82170", exact_text: false).click
    assert_selector '.shop-show__relatedLinks a[href="/areas/suita/smoking/seat-smoking"]'
    find('.shop-show__relatedLinks a[href="/areas/suita/genre/izakaya"]').click
    assert_selector "h1", text: "吹田市で喫煙できる居酒屋"
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "read page specific condition guidance and follow only published links on mobile" do
    Shop.update_all(smoking_unverified: false)
    now = Time.current
    Shop.insert_all!(Array.new(8) do |i|
      { name: "別条件#{i}", address: "大阪府吹田市江坂町2-1", nearest_station: "江坂駅から200m", genre: "カフェ", approved: true,
        on_hold: false, smoking_unverified: false, smoking_area: i < 3 ? 1 : 0, smoking_type: 0, created_at: now, updated_at: now }
    end)
    visit "/areas/suita/genre/izakaya"
    assert_selector ".geo-guide", text: "掲載20件のうち、居酒屋の条件に該当する店舗は12件"
    within(".geo-guide") do
      assert_selector "[data-smoking-condition='seat-smoking']", text: "この一覧内 12件"
      assert_selector "[data-smoking-condition='smoking-room']", text: "この一覧内 0件"
    end
    page.execute_script("document.querySelector('.geo-guide').scrollIntoView()")
    page.save_screenshot(Rails.root.join("tmp/geographic-guide-desktop.png"))
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    page.execute_script("document.querySelector('.geo-guide').scrollIntoView()")
    page.save_screenshot(Rails.root.join("tmp/geographic-guide-mobile.png"))
    # The genre has the same seat-smoking set, so its compound destination
    # canonicalizes to the genre and must not be offered as a separate link.
    within(".geo-guide") { assert_no_selector "a[href='/areas/suita/smoking/seat-smoking']" }
    find('.geo-breadcrumb a[href="/areas/suita"]').click
    find(".geo-context a[href='/areas/suita/smoking/seat-smoking']").click
    assert_selector "h1", text: "吹田市の席で喫煙可の店"
    assert_selector ".shop-card__titleLink", count: 15
    assert_selector ".geo-guide [data-smoking-condition='seat-smoking']", text: "この一覧内 15件"
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
