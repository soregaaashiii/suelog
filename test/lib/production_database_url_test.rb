require "test_helper"
require "yaml"
require "erb"
require Rails.root.join("lib/production_database_url")

class ProductionDatabaseUrlTest < ActiveSupport::TestCase
  test "explicit private host preserves credentials database port and TLS options" do
    original = "postgresql://example%40user:example%3Apw@db.example.test:5432/example_db?sslmode=verify-full&connect_timeout=5"
    result = ProductionDatabaseUrl.resolve(original, "dpg-example-a")
    assert_equal "dpg-example-a", URI.parse(result).host
    assert_equal original.sub("db.example.test", "dpg-example-a"), result
    assert_equal original, ProductionDatabaseUrl.resolve(original)
    assert_nil ProductionDatabaseUrl.resolve(nil)
    assert_raises(ArgumentError) { ProductionDatabaseUrl.resolve(original, "bad/host?x") }
    assert_raises(ArgumentError) { ProductionDatabaseUrl.resolve("https://example.test", "dpg-example-a") }
  end

  test "production roles retain pool capacity and share bounded non-destructive session settings" do
    old_url, old_host = ENV["DATABASE_URL"], ENV["DATABASE_INTERNAL_HOST"]
    ENV["DATABASE_URL"] = "postgresql://example:example@db.example.test/example_db"
    ENV["DATABASE_INTERNAL_HOST"] = "dpg-example-a"
    data = YAML.safe_load(ERB.new(Rails.root.join("config/database.yml").read).result, aliases: true)
    production = data.fetch("production")
    assert_equal ENV.fetch("DB_POOL", ENV.fetch("RAILS_MAX_THREADS", 5).to_i + 2).to_i, production.fetch("primary").fetch("pool").to_i
    %w[primary cache queue cable].each do |role|
      config = production.fetch(role)
      assert_equal "dpg-example-a", URI.parse(config.fetch("url")).host
      assert_equal 60, config.fetch("idle_timeout")
      assert_equal 180, config.fetch("max_age")
      assert_equal "1MB", config.fetch("variables").fetch("work_mem")
      assert_equal "4MB", config.fetch("variables").fetch("maintenance_work_mem")
      assert_equal "off", config.fetch("variables").fetch("jit")
      assert_equal 0, config.fetch("variables").fetch("max_parallel_workers_per_gather")
      assert_equal 5, config.fetch("pool") unless role == "primary"
    end
  ensure
    ENV["DATABASE_URL"], ENV["DATABASE_INTERNAL_HOST"] = old_url, old_host
  end
end
