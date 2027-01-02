# Local synthetic fixture, never production. Compare the deployed classifiers and
# sitemap implementation on identical records, with exactly three new root pages.
require "tmpdir"
raise "local SQLite test DB required" unless Rails.env.test? && ActiveRecord::Base.connection.adapter_name == "SQLite"
require Rails.root.join("test/support/shop_discovery_navigation_helpers")
Object.new.extend(ShopDiscoveryNavigationHelpers).seed_discovery_navigation
SeoPageRevision.delete_all
SeoPageSetting.delete_all
baseline = "d18890f9981cbf3aa55d00540a8e300294f77ead"
classes = %w[SeoIndexPolicy GeographicFacets ShopDiscoveryPages PublicSitemap].to_h { |name| [ name, Object.const_get(name) ] }
prior = classes.to_h do |name, _klass|
  file = "app/services/#{name.underscore}.rb"
  source = IO.popen([ "git", "show", "#{baseline}:#{file}" ], &:read)
  raise "missing baseline" unless $?.success?
  Object.class_eval(source.sub("class #{name}", "class PriorTraffic#{name}"), file, 1)
  [ name, Object.const_get("PriorTraffic#{name}") ]
end
capture = lambda do |implementations|
  implementations.each { |name, klass| Object.send(:remove_const, name); Object.const_set(name, klass) }
  Dir.mktmpdir("traffic-publication-parity") do |directory|
    Thread.current[:seo_snapshot_directory] = Pathname(directory)
    SeoSnapshot.clear_memory!
    SeoSnapshot.refresh!(required: true)
    sections = SeoSnapshot.read.fetch("sections")
    rows = sections.fetch(:catalog_rows)
    paths = ->(chunks) { Array(chunks).flat_map { |xml| Nokogiri::XML(xml).xpath("//*[local-name()='loc']").map(&:text) }.sort }
    { rows: rows.map { |row| row.values_at(:path, :kind, :count, :status, :canonical, :reason) },
      memberships: sections.fetch(:discovery).transform_values { |ids| SeoIdSet.fingerprint(ids) },
      sitemap: paths.call(sections.fetch(:sitemap_pages)), facets: paths.call(sections.fetch(:sitemap_facets)),
      counts: { candidates: rows.size, index: rows.count { |row| row[:status] == "index" }, noindex: rows.count { |row| row[:status] == "noindex" },
        not_found: rows.count { |row| row[:status] == "not_found" },
        regions: GeographicDirectory.new.regions.size, stations: GeographicDirectory.new.stations.size,
        genres: GeographicFacets.genres.size,
        populated_regions: rows.count { |row| row[:kind] == "region" && row[:count].to_i.positive? },
        populated_stations: rows.count { |row| row[:kind] == "station" && row[:count].to_i.positive? },
        populated_genres: rows.filter_map { |row| row[:path][%r{/genre/([a-z0-9-]+)}, 1] if row[:kind] == "genre" && row[:count].to_i.positive? }.uniq.size,
        population_thresholds: [ 1, 3, 5, 10 ].to_h { |minimum| [ minimum, rows.count { |row| row[:count].to_i >= minimum } ] },
        compounds: rows.count { |row| row[:kind] == "compound" },
        kinds: rows.group_by { |row| row[:kind] }.transform_values(&:size) } }
  ensure
    Thread.current[:seo_snapshot_directory] = nil
    SeoSnapshot.clear_memory!
  end
end
begin
  before = capture.call(prior)
  after = capture.call(classes)
  additions = %w[/statistics /guide/smoking /en/guide/smoking].map { |path| "https://suelog.jp#{path}" }.sort
  raise "classification or membership changed" unless before.values_at(:rows, :memberships, :facets) == after.values_at(:rows, :memberships, :facets)
  raise "unexpected sitemap change" unless (after[:sitemap] - before[:sitemap]) == additions && (before[:sitemap] - after[:sitemap]).empty?
  puts({ baseline: baseline, synthetic_local_data: true, public_fixture_shops: Shop.approved.count,
    before: before[:counts].merge(sitemap_page_urls: before[:sitemap].size, sitemap_facet_urls: before[:facets].size),
    after: after[:counts].merge(sitemap_page_urls: after[:sitemap].size, sitemap_facet_urls: after[:facets].size),
    exact_memberships_equal: true, classifications_equal: true, sitemap_additions: additions, sitemap_removals: [] }.to_json)
ensure
  classes.each { |name, klass| Object.send(:remove_const, name); Object.const_set(name, klass) }
end
