# Compare the deployed classifiers against the follow-up on identical local data.
require "tmpdir"
raise "local SQLite test DB required" unless Rails.env.test? && ActiveRecord::Base.connection.adapter_name == "SQLite"
require Rails.root.join("test/support/shop_discovery_navigation_helpers")
Object.new.extend(ShopDiscoveryNavigationHelpers).seed_discovery_navigation
SeoPageRevision.delete_all
SeoPageSetting.delete_all
baseline = ENV.fetch("SEO_BASELINE_COMMIT", "aaa971d0b95dd07bd7f4c9409c4fff0897c166df")
classes = { "SeoIndexPolicy" => SeoIndexPolicy, "GeographicFacets" => GeographicFacets, "ShopDiscoveryPages" => ShopDiscoveryPages }
prior = classes.to_h do |name, _klass|
  file = Rails.root.join("app/services/#{name.underscore}.rb").relative_path_from(Rails.root).to_s
  source = IO.popen([ "git", "show", "#{baseline}:#{file}" ], &:read)
  Object.class_eval(source.sub("class #{name}", "class Prior#{name}"), file, 1)
  [ name, Object.const_get("Prior#{name}") ]
end
capture = lambda do |implementations|
  implementations.each { |name, klass| Object.send(:remove_const, name); Object.const_set(name, klass) }
  Dir.mktmpdir("seo-default-parity") do |directory|
    Thread.current[:seo_snapshot_directory] = Pathname(directory)
    SeoSnapshot.clear_memory!
    SeoSnapshot.refresh!(required: true)
    sections = SeoSnapshot.read.fetch("sections")
    { rows: sections.fetch(:catalog_rows).map { |row| row.values_at(:path, :kind, :count, :status, :canonical, :reason) },
      discovery_ids: sections.fetch(:discovery).transform_values { |ids| SeoIdSet.fingerprint(ids) },
      sitemap_pages: sections.fetch(:sitemap_pages), sitemap_facets: sections.fetch(:sitemap_facets) }
  ensure
    Thread.current[:seo_snapshot_directory] = nil
    SeoSnapshot.clear_memory!
  end
end
begin
  before = capture.call(prior)
  after = capture.call(classes)
  raise "default publication, memberships or sitemap changed" unless before == after
  puts({ baseline_commit: baseline, candidate_pages: after[:rows].size,
    index_pages: after[:rows].count { |row| row[3] == "index" }, default_candidate_delta: 0, default_index_delta: 0,
    exact_memberships_equal: true, canonical_and_reasons_equal: true, sitemap_equal: true, synthetic_local_data: true }.to_json)
ensure
  classes.each { |name, klass| Object.send(:remove_const, name); Object.const_set(name, klass) }
end
