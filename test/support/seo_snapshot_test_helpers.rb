require "tmpdir"

module SeoSnapshotTestHelpers
  def with_precomputed_seo_snapshot
    original_path = Thread.current[:seo_snapshot_directory]
    original_strict = Thread.current[:seo_snapshot_strict]
    directory = Pathname(Dir.mktmpdir("seo-precomputed-test"))
    Thread.current[:seo_snapshot_directory] = directory
    SeoSnapshot.clear_memory!
    SeoSnapshot.refresh!(required: true)
    Thread.current[:seo_snapshot_strict] = true
    yield
  ensure
    Thread.current[:seo_snapshot_directory] = original_path
    Thread.current[:seo_snapshot_strict] = original_strict
    SeoSnapshot.clear_memory!
    FileUtils.remove_entry(directory) if directory&.exist?
  end
end
