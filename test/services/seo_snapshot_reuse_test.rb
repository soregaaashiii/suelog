require "test_helper"

class SeoSnapshotReuseTest < ActiveSupport::TestCase
  test "every structural dependency invalidates all derived output and absent legacy metadata rebuilds" do
    rows = [{ id: 7, name: "店舗", opening_hours_json: { "monday" => { "open" => "11:00" } } }]
    dependency_values = SeoSnapshotSource::DEPENDENCIES.to_h { |key| [key, ["same"]] }
    source = fixture_source(rows)
    digest = source.source_rows_digest
    expected = Digest::SHA256.new
    rows.each { |row| encoded = JSON.generate(row); expected.update("#{encoded.bytesize}:").update(encoded) }
    assert_equal expected.hexdigest, digest
    assert_equal digest, fixture_source(Marshal.load(Marshal.dump(rows))).source_rows_digest
    prior = { "source_rows_digest" => digest, "sections" => dependency_values.merge(SeoSnapshotSource::DERIVED.to_h { |key| [key, ["old"]] }) }
    SeoSnapshotSource::DEPENDENCIES.each do |changed_key|
      current = fixture_source(rows, prior)
      current.sections.merge!(dependency_values).merge!(changed_key => ["changed"])
      SeoSnapshotSource::DERIVED.each { |key| assert_equal ["fresh"], current.fetch(key) { ["fresh"] }, changed_key.to_s }
      assert_empty current.reused_sections
    end
    legacy = fixture_source(rows, prior.except("source_rows_digest"))
    legacy.sections.merge!(dependency_values)
    assert_equal ["fresh"], legacy.fetch(:catalog_rows) { ["fresh"] }
    assert_empty legacy.reused_sections
    incomplete = fixture_source(rows, prior)
    assert_equal ["fresh"], incomplete.fetch(:catalog_rows) { ["fresh"] }
  end

  private

  def fixture_source(rows, previous = nil)
    SeoSnapshotSource.new(previous: previous).tap { |source| source.define_singleton_method(:public_rows) { rows } }
  end
end
