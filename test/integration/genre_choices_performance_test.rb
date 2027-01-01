require "test_helper"
require_relative "../support/genre_catalog_fixture"

class GenreChoicesPerformanceTest < ActionDispatch::IntegrationTest
  include GenreCatalogFixture
  setup do
    setup_genre_catalog
    genre_shop("キャッシュ確認", genre: "カフェ")
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end
  teardown { Rails.cache = @original_cache; Genres::Indexer.clear_cache! }

  test "root search child and recent responses avoid catalog queries on repeat" do
    [ {}, { q: "カフェ" }, { parent: category("cafe").id }, { ids: genre_named("カフェ").id.to_s } ].each do |params|
      get genre_choices_path, params: params
      assert_response :success
      first = response.parsed_body
      queries = []
      ActiveRecord::Base.uncached do
        ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] }, "sql.active_record") do
          get genre_choices_path, params: params
        end
      end
      assert_response :success
      assert_equal first, response.parsed_body
      assert queries.none? { |sql| sql.include?("genre_nodes") || sql.include?("shop_genre_memberships") }
    end
  end

  test "alternate searches reuse counts and browsing counts the parent and children together" do
    queries = []
    capture = ->(*args) { queries << args.last[:sql] }
    ActiveRecord::Base.uncached do
      ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
        get genre_choices_path, params: { parent: category("cafe").id }
      end
    end
    assert_response :success
    assert_equal 1, response.parsed_body.fetch("current").fetch("count")
    assert_equal 1, queries.grep(/COUNT\(DISTINCT.*shop_id/i).size
    get genre_choices_path, params: { q: "カフェ" }
    first = response.parsed_body
    queries.clear
    ActiveRecord::Base.uncached do
      ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
        get genre_choices_path, params: { q: "カフェ " }
      end
    end
    assert_response :success
    assert_equal first, response.parsed_body
    assert_empty queries.grep(/COUNT\(DISTINCT.*shop_id/i)
  end
end
