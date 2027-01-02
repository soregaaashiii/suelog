require "test_helper"
require "googleauth"

class SearchConsoleApiAuthTest < ActiveSupport::TestCase
  KEYS = %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET GOOGLE_REFRESH_TOKEN GOOGLE_APPLICATION_CREDENTIALS SEARCH_CONSOLE_CREDENTIALS_PATH SEARCH_CONSOLE_PROPERTY SEARCH_CONSOLE_API_ENABLED].freeze

  setup do
    @saved_env = KEYS.to_h { |key| [ key, ENV[key] ] }
    KEYS.each { |key| ENV.delete(key) }
    ENV["GOOGLE_CLIENT_ID"] = "test-client"
    ENV["GOOGLE_CLIENT_SECRET"] = "test-secret"
    ENV["GOOGLE_REFRESH_TOKEN"] = "test-refresh"
    ENV["SEARCH_CONSOLE_PROPERTY"] = "sc-domain:suelog.jp"
  end
  teardown { @saved_env.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value } }

  test "existing OAuth keys are reusable but never enable acquisition implicitly" do
    assert SearchConsoleApi::Config.oauth?
    assert_empty SearchConsoleApi::Config.missing
    assert_not SearchConsoleApi::Config.ready?
    ENV["SEARCH_CONSOLE_API_ENABLED"] = "true"
    assert SearchConsoleApi::Config.ready?
    ENV.delete("GOOGLE_REFRESH_TOKEN")
    assert_not SearchConsoleApi::Config.ready?
  end

  test "an explicitly selected invalid key file does not fall back to another identity" do
    ENV["SEARCH_CONSOLE_CREDENTIALS_PATH"] = Rails.root.join("tmp/nonexistent-gsc-key.json").to_s
    assert_not SearchConsoleApi::Config.oauth?
    assert SearchConsoleApi::Config.missing.any? { |name| name.include?("CREDENTIALS_PATH") }
  end

  test "OAuth construction is read only and does not request a token on page inspection" do
    fake_authorizer = Object.new
    calls = []
    constructor = lambda do |**options|
      calls << options
      fake_authorizer
    end
    original = Google::Auth::UserRefreshCredentials.method(:new)
    Google::Auth::UserRefreshCredentials.define_singleton_method(:new, constructor)
    begin
      service = SearchConsoleApi::Client.new.send(:service)
      assert_same fake_authorizer, service.authorization
      assert_equal [ "https://www.googleapis.com/auth/webmasters.readonly" ], calls.sole.fetch(:scope)
      assert_equal 0, service.request_options.retries
    ensure
      Google::Auth::UserRefreshCredentials.define_singleton_method(:new, original)
    end
  end

  test "OAuth failures are classified as blocked authentication without exposing upstream text" do
    api = Object.new
    api.define_singleton_method(:query_searchanalytic) { |*| raise Signet::AuthorizationError.new("untrusted oauth body") }
    client = SearchConsoleApi::Client.new
    client.define_singleton_method(:service) { api }
    error = assert_raises(SearchConsoleApi::Client::Failure) do
      client.query(property: "sc-domain:suelog.jp", search_type: "web", day: Date.current - 3, dimensions: [ "page" ], offset: 0, limit: 1000)
    end
    assert_equal 401, error.status
    assert_not_includes error.message, "untrusted"
    assert_nil error.cause
  end
end
