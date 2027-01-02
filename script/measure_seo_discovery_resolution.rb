# Synthetic public-URL resolution only; no production DB or external API calls.
raise "local test environment required" unless Rails.env.test?
mode = ARGV.fetch(0)
count = Integer(ENV.fetch("SEO_SYNTHETIC_PAGES", "93092"))
config = { "label" => "地域1" }
directory = Object.new
directory.define_singleton_method(:regions) { { "region-1" => config } }
directory.define_singleton_method(:definition) { |kind, slug| config.merge("kind" => kind, "slug" => slug) if kind == "region" && slug == "region-1" }
if mode == "baseline"
  source = IO.popen([ "git", "show", "origin/main:app/services/shop_discovery_pages.rb" ], &:read)
  Object.class_eval(source.sub("class ShopDiscoveryPages", "class PriorShopDiscoveryPages"))
  pages = PriorShopDiscoveryPages.new(directory)
  pages.define_singleton_method(:definitions) do
    Array.new(count) do |i|
      build_definition("/areas/region-#{i}", { "label" => "地域#{i}", "slug" => "region-#{i}" }, "hours/daytime")
    end
  end
elsif mode == "bounded"
  pages = ShopDiscoveryPages.new(directory)
  pages.define_singleton_method(:definitions) { raise "unbounded public resolution" }
  pages.define_singleton_method(:contexts) { raise "unbounded public contexts" }
else
  raise "baseline or bounded required"
end
GC.start
before = GC.stat(:total_allocated_objects)
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
entry = pages.definition("/areas/region-1/hours/daytime")
raise "different resolved content" unless entry[:label] == "地域1の昼営業の喫煙可能店舗"
puts({ mode: mode, synthetic_candidate_pages: count, seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
  allocated_objects: GC.stat(:total_allocated_objects) - before, resolved_path: entry[:path], production_load_test: false }.to_json)
