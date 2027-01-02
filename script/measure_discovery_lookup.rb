# frozen_string_literal: true

raise "local test environment required" unless Rails.env.test?
source = IO.popen([ "git", "show", "66b7ab12b13f6e3c33fbc81c2f70519d5901cd57:app/services/shop_discovery_pages.rb" ], &:read)
Object.class_eval(source.sub("class ShopDiscoveryPages", "class PriorDiscoveryPages"))

class FixtureDiscoveryDirectory
  attr_reader :regions, :stations
  def initialize(count)
    @regions = count.times.to_h { |i| [ "region-#{i}", { "label" => "Region #{i}" } ] }
    @stations = count.times.to_h { |i| [ "station-#{i}", { "label" => "Station #{i}" } ] }
    @stats = { "facets" => GeographicFacets::GENRES.to_h { |slug, _| [ "genre/#{slug}", { "count" => 12 } ] } }
  end
  def definition(kind, slug)
    data = (kind == "station" ? stations : regions)[slug]
    data&.merge("kind" => kind, "slug" => slug)
  end
  def stats(_entry) = @stats
end

prior_genres = SeoGenreMaster.method(:snapshot)
SeoGenreMaster.define_singleton_method(:snapshot) { {} }
count = 300
directory = FixtureDiscoveryDirectory.new(count)
missing = Object.new
missing.define_singleton_method(:key?) { |_| true }
states = Hash.new({ published: true })
classes = [ PriorDiscoveryPages, ShopDiscoveryPages ].map do |parent|
  Class.new(parent) do
    define_method(:snapshot) { missing }
    define_method(:decisions) { states }
    define_method(:decision) { |_| { published: true } }
  end
end
base = "/stations/station-#{count - 1}/genre/izakaya"
path = "#{base}/hours/late-night"
expected_pages = classes.first.new(directory)
expected = [ expected_pages.definition(path), expected_pages.published.select { |entry| entry[:base] == base } ]
measurements = { prior: [], current: [] }
4.times do
  classes.each_with_index do |klass, index|
    pages = klass.new(directory)
    GC.start
    before = GC.stat(:total_allocated_objects)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    definition = pages.definition(path)
    links = index.zero? ? pages.published.select { |entry| entry[:base] == base } : pages.published_for(base)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    raise "definition or published links changed" unless expected == [ definition, links ]
    measurements.fetch(index.zero? ? :prior : :current) << { seconds: elapsed, allocated_objects: GC.stat(:total_allocated_objects) - before }
  end
end
puts({ fixture_regions: count, fixture_stations: count, compiled_definitions: expected_pages.definitions.size,
  measurements: measurements, same_definitions_and_links: true, production_requests: 0, database_queries: 0 }.to_json)
SeoGenreMaster.define_singleton_method(:snapshot, prior_genres)
