require "application_system_test_case"

class ArticleSidebarLinksTest < ApplicationSystemTestCase
  test "links follow scrolling only when no sidebar ad exists" do
    Article.update_all(published: false)
    Shop.update_all(approved: false)
    content = (1..90).map { |i| "<p>本文 #{i}：サイドバーの追従を確認します。</p>" }.join
    article = Article.create!(title: "サイドバー確認", slug: "sidebar-follow-check", published: true,
      body: "[sidebar_links]#{content}")
    visit article_path(article)
    assert_selector ".sidebar-links .sidebar-box", count: 2
    scroll_to_position(900)
    assert_equal "fixed", page.evaluate_script("getComputedStyle(document.querySelector('.sidebar-links')).position")
    assert_in_delta 8, page.evaluate_script("document.querySelector('.sidebar-links').getBoundingClientRect().top"), 1
    assert_selector ".sidebar-links", text: "おすすめ特集"
    scroll_to_position(100000)
    assert page.evaluate_script("document.querySelector('.sidebar-links').getBoundingClientRect().bottom <= document.querySelector('.site-footer').getBoundingClientRect().top + 1")
    scroll_to_position(0)
    assert_equal "static", page.evaluate_script("getComputedStyle(document.querySelector('.sidebar-links')).position")
    scroll_to_position(900)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 900, deviceScaleFactor: 1, mobile: true)
    scroll_to_position(900)
    assert_equal "static", page.evaluate_script("getComputedStyle(document.querySelector('.sidebar-links')).position")
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    article.update!(body: "[sidebar_links][sidebar_ad]<p>広告枠</p>[/sidebar_ad]#{content}")
    visit article_path(article)
    scroll_to_position(900)
    assert_equal "fixed", page.evaluate_script("getComputedStyle(document.querySelector('.sidebar-box--ad')).position")
    assert_equal "static", page.evaluate_script("getComputedStyle(document.querySelector('.sidebar-links')).position")
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  def scroll_to_position(y)
    page.driver.browser.execute_async_script("const done=arguments[0]; document.documentElement.style.scrollBehavior='auto'; window.scrollTo(0, #{y}); requestAnimationFrame(() => requestAnimationFrame(done));")
  end
end
