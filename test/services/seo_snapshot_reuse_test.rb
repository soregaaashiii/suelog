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

  test "geography reuse requires current rows and both current masters before deriving anything" do
    rows = [{ id: 1, name: "店" }]
    prior = { "source_rows_digest" => fixture_source(rows).source_rows_digest,
      "sections" => { geography: ["verified result"], area_master: [1], genre_master: [2] } }
    source = fixture_source(rows, prior)
    source.sections.merge!(area_master: [1], genre_master: [2])
    assert_same prior.fetch("sections").fetch(:geography), source.fetch(:geography) { flunk "unchanged geography should be reused" }
    %i[area_master genre_master].each do |key|
      changed = fixture_source(rows, prior)
      changed.sections.merge!(area_master: [1], genre_master: [2]).merge!(key => ["updated"])
      assert_equal ["fresh"], changed.fetch(:geography) { ["fresh"] }
      assert_empty changed.reused_sections
    end
    changed_rows = fixture_source([{ id: 1, name: "changed" }], prior)
    changed_rows.sections.merge!(area_master: [1], genre_master: [2])
    assert_equal ["fresh"], changed_rows.fetch(:geography) { ["fresh"] }
    incomplete = fixture_source(rows, prior)
    assert_equal ["fresh"], incomplete.fetch(:geography) { ["fresh"] }
  end

  private

  def fixture_source(rows, previous = nil)
    SeoSnapshotSource.new(previous: previous).tap { |source| source.define_singleton_method(:public_rows) { rows } }
  end
end
