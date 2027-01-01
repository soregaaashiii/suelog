require "test_helper"
require "tmpdir"

class SeoSnapshotCheckpointTest < ActiveSupport::TestCase
  setup do
    @directory = Pathname(Dir.mktmpdir("seo-checkpoints"))
    @checkpoint = SeoSnapshotCheckpoint.new(directory: @directory)
  end

  teardown { FileUtils.remove_entry(@directory) }

  test "a stopped build resumes only completed sections with freshly matching data" do
    first = source
    assert_equal({ "region" => [1] }, first.fetch(:geography) { { "region" => [1] } })
    second = source
    assert_equal({ "region" => [1] }, second.fetch(:geography) { flunk "must resume the saved section" })
    assert_equal [:geography], second.reused_sections
    assert_equal ["changed rows"], source([{ id: 1, name: "changed" }]).fetch(:geography) { ["changed rows"] }
    assert_equal ["changed master"], source.tap { |value| value.sections[:area_master] = [2] }.fetch(:geography) { ["changed master"] }
    assert_not @directory.join("current-v#{SeoSnapshot::VERSION}.marshal.gz").exist?
  end

  test "all derived dependencies and implementation changes invalidate saved work" do
    first = source
    SeoSnapshotSource::DEPENDENCIES.each { |key| first.sections[key] ||= [key.to_s] }
    assert_equal ["saved"], first.fetch(:catalog_rows) { ["saved"] }
    second = source
    second.sections.merge!(first.sections.except(:catalog_rows))
    assert_equal ["saved"], second.fetch(:catalog_rows) { flunk "same dependencies must resume" }
    third = source
    third.sections.merge!(first.sections.except(:catalog_rows)).merge!(legacy: ["changed"])
    assert_equal ["fresh"], third.fetch(:catalog_rows) { ["fresh"] }
    changed_code = SeoSnapshotCheckpoint.new(directory: @directory)
    changed_code.define_singleton_method(:implementation_signature) { "new implementation" }
    assert_equal ["new code"], source(checkpoint: changed_code).fetch(:geography) { ["new code"] }
  end

  test "truncated checkpoints rebuild and never silently publish partial data" do
    first = source
    first.fetch(:geography) { { "region" => [1] } }
    @directory.join("geography.marshal.gz").write("truncated")
    assert_equal ["rebuilt"], source.fetch(:geography) { ["rebuilt"] }
    assert_empty Dir[@directory.join("checkpoint*").to_s]
  end

  test "invalidated work is rebuilt without touching unrelated artifacts" do
    source.fetch(:geography) { { "region" => [1] } }
    unrelated = @directory.join("current.marshal.gz")
    unrelated.write("last normal artifact")
    @checkpoint.invalidate!
    assert_equal "last normal artifact", unrelated.read
    assert_not @directory.join("geography.marshal.gz").exist?
    assert_equal ["fresh"], source.fetch(:geography) { ["fresh"] }
  end

  private

  def source(rows = [{ id: 1, name: "店" }], checkpoint: @checkpoint)
    SeoSnapshotSource.new(checkpoint: checkpoint).tap do |value|
      value.define_singleton_method(:public_rows) { rows }
      value.sections.merge!(area_master: [1], genre_master: [2])
    end
  end
end
