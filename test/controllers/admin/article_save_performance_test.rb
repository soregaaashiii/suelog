require "test_helper"

class Admin::ArticleSavePerformanceTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]),
      "User-Agent" => "Mozilla/5.0 Chrome/138.0 Safari/537.36" }
    @calls = []
    calls = @calls
    @original_log = AicooActivityLogger.method(:log)
    AicooActivityLogger.define_singleton_method(:log) { |**attrs| calls << attrs; raise "external service unavailable" }
    clear_enqueued_jobs
  end

  teardown do
    AicooActivityLogger.define_singleton_method(:log, @original_log)
    clear_enqueued_jobs
  end

  test "create update and delete commit without waiting for external delivery" do
    assert_enqueued_with(job: AicooActivityDeliveryJob) do
      post admin_articles_path, params: { article: { title: "保存速度確認", slug: "save-speed", body: "<p>保存する本文</p>", seo_title: "SEO確認" } }, headers: @headers
    end
    assert_redirected_to admin_articles_path
    article = Article.find_by!(slug: "save-speed")
    assert_includes article.body.to_plain_text, "保存する本文"
    payload = enqueued_jobs.last[:args].first
    assert_equal "article_created", payload["activity_type"]
    assert_equal article.id, payload["source_id"]
    assert_enqueued_with(job: AicooActivityDeliveryJob) do
      patch admin_article_path(article), params: { article: { title: "保存後", body: "<p>更新後の本文</p>", published: "1" } }, headers: @headers
    end
    assert_redirected_to admin_articles_path
    assert article.reload.published?
    assert_includes article.body.to_plain_text, "更新後の本文"
    assert_equal "article_published", enqueued_jobs.last[:args].first["activity_type"]
    assert_enqueued_with(job: AicooActivityDeliveryJob) do
      delete admin_article_path(article), headers: @headers
    end
    assert_redirected_to admin_articles_path
    assert_not Article.exists?(article.id)
    assert_equal "article_deleted", enqueued_jobs.last[:args].first["activity_type"]
    assert_empty @calls
  end

  test "invalid input stays editable and does not queue a delivery" do
    assert_no_enqueued_jobs do
      post admin_articles_path, params: { article: { title: "", body: "入力本文" } }, headers: @headers
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "入力本文"
    assert_empty @calls
  end
end
