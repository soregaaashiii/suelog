require "application_system_test_case"

class AdminArticlePreviewTest < ApplicationSystemTestCase
  test "scheduled preview uses public typography table layout and eyecatch" do
    transformer = ActiveStorage.variant_transformer
    ActiveStorage.variant_transformer = ActiveStorage::Transformers::ImageMagick
    article = Article.create!(title: "予約記事のプレビュー確認", slug: "browser-scheduled-preview", published: true, published_at: 1.day.from_now,
      body: "<p>保存済みの本文です。</p><table><tr><th>項目</th><th>内容</th></tr><tr><td>見た目</td><td>公開ページと共通</td></tr></table>")
    article.eyecatch.attach(io: File.open(Rails.root.join("app/assets/images/fallbacks/cafe.jpg")), filename: "preview-eye.jpg", content_type: "image/jpeg")
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    server = Capybara.current_session.server
    visit "http://#{ERB::Util.url_encode(credentials[1])}:#{ERB::Util.url_encode(credentials[2])}@#{server.host}:#{server.port}#{admin_articles_path}"
    assert_selector "td", text: "公開予約"
    click_link "プレビュー", href: preview_admin_article_path(article)
    preview_window = windows.last
    within_window preview_window do
      assert_selector ".article-main h1", text: article.title
      assert_selector ".article-main table", text: "公開ページと共通"
      assert_selector ".article-main img[src*='preview-eye.jpg']"
      assert_no_selector ".admin-nav"
      preview_style = page.evaluate_script("['.article-main', '.article-main table', '.article-main th'].map(selector => { const style = getComputedStyle(document.querySelector(selector)); return [style.fontFamily, style.fontSize, style.color, style.backgroundColor, style.padding] })")
      assert_not article.reload.publishable?
      article.update_columns(published_at: 1.day.ago)
      visit article_path(article)
      assert_selector ".article-main h1", text: article.title
      public_style = page.evaluate_script("['.article-main', '.article-main table', '.article-main th'].map(selector => { const style = getComputedStyle(document.querySelector(selector)); return [style.fontFamily, style.fontSize, style.color, style.backgroundColor, style.padding] })")
      assert_equal preview_style, public_style
    end
  ensure
    ActiveStorage.variant_transformer = transformer
  end
end
