require "application_system_test_case"

class AdminArticlePerformanceTest < ApplicationSystemTestCase
  test "editor navigation does not accumulate listeners and preserves editing and images" do
    previous_transformer = ActiveStorage.variant_transformer
    ActiveStorage.variant_transformer = ActiveStorage::Transformers::ImageMagick
    first = Article.create!(title: "編集画面軽量化A", slug: "editor-performance-a", body: "変更前の本文", published: false)
    second = Article.create!(title: "編集画面軽量化B", slug: "editor-performance-b", body: "別記事の本文", published: false)
    first.eyecatch.attach(io: File.open(Rails.root.join("app/assets/images/fallbacks/cafe.jpg")), filename: "editor-eye.jpg", content_type: "image/jpeg")
    blob_id = first.eyecatch.blob_id
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    server = Capybara.current_session.server
    visit "http://#{ERB::Util.url_encode(credentials[1])}:#{ERB::Util.url_encode(credentials[2])}@#{server.host}:#{server.port}#{edit_admin_article_path(first)}"
    visit edit_admin_article_path(first)
    assert_selector "trix-editor[contenteditable]"
    assert_selector "img[src*='representations'][src*='editor-eye.jpg']"
    page.execute_script(<<~JS)
      window.articleTurboListenerAdds = 0;
      const original = document.addEventListener;
      document.addEventListener = function(type, ...args) {
        if (type === 'turbo:load' || type === 'DOMContentLoaded') window.articleTurboListenerAdds++;
        return original.call(this, type, ...args);
      };
    JS
    [second, first, second, first].each do |article|
      page.execute_script("Turbo.visit(#{edit_admin_article_path(article).to_json})")
      assert_field "article_title", with: article.title
      assert_selector "trix-editor[contenteditable]"
    end
    assert_equal 0, page.evaluate_script("window.articleTurboListenerAdds")
    click_on "表を作成・編集"
    assert_selector "dialog[open]"
    find("textarea[aria-label='1行1列']").set("最初のセル")
    find("[data-article-table-target='rows']").set("100")
    find("[data-article-table-target='columns']").set("20")
    page.execute_script(<<~JS)
      window.articleGridWrites = 0;
      new MutationObserver(records => window.articleGridWrites += records.length)
        .observe(document.querySelector('[data-article-table-target="grid"]'), { childList: true });
    JS
    click_on "行・列数を変更"
    assert_selector "[data-article-table-target='grid'] tr", count: 100
    assert_selector "[data-article-table-target='grid'] textarea", count: 2000
    assert_equal 1, page.evaluate_script("window.articleGridWrites")
    assert_equal "最初のセル", find("textarea[aria-label='1行1列']").value
    find("textarea[aria-label='100行20列']").set("最後のセル")
    click_on "表を反映する"
    assert_selector "trix-editor table tr", count: 100
    click_on "店舗カード"
    assert_selector "trix-editor", text: "[shop id=1]"
    assert_equal 1, page.evaluate_script("document.querySelector('trix-editor').editor.getDocument().toString().split('[shop id=1]').length - 1")
    fill_in "article_title", with: "保存後も編集可能"
    click_on "保存", exact: true
    assert_current_path admin_articles_path
    assert_selector "img[src*='representations'][src*='editor-eye.jpg']"
    assert_equal blob_id, first.reload.eyecatch.blob_id
    visit edit_admin_article_path(first)
    assert_field "article_title", with: "保存後も編集可能"
    assert_selector "trix-editor", text: "変更前の本文"
    assert_selector "trix-editor table tr", count: 100
    assert_selector "trix-editor table", text: "最初のセル"
    assert_selector "trix-editor table", text: "最後のセル"
    assert_selector "trix-editor", text: "[shop id=1]"
    page.execute_script("document.querySelectorAll('img').forEach(img => img.loading = 'eager')")
    Selenium::WebDriver::Wait.new(timeout: 10).until { page.evaluate_script("[...document.images].every(img => img.complete && img.naturalWidth > 0)") }
  ensure
    ActiveStorage.variant_transformer = previous_transformer
  end
end
