require "test_helper"
require "tmpdir"

class SeoSnapshotPublicationTest < ActiveSupport::TestCase
  setup do
    @directory = Pathname(Dir.mktmpdir("seo-publication-test"))
    Thread.current[:seo_snapshot_directory] = @directory
    SeoSnapshot.clear_memory!
  end

  teardown do
    Thread.current[:seo_snapshot_directory] = nil
    SeoSnapshot.clear_memory!
    FileUtils.remove_entry(@directory)
  end

  test "refresh installs immutable prepared data without first visitor decompressing" do
    first = generation(1)
    SeoSnapshot.publish(first)
    replace_method(Zlib::GzipReader, :open, ->(*) { flunk "visitor must not reload a freshly published generation" }) do
      SeoSnapshot.pinned do
        assert_same first, SeoSnapshot.read
        second = generation(2)
        SeoSnapshot.publish(second)
        assert_same first, SeoSnapshot.read, "an in-flight reader remains pinned"
      end
      SeoSnapshot.pinned do
        assert_equal 2, SeoSnapshot.read.fetch("source_shop_count")
        assert SeoSnapshot.read.fetch("sections").frozen?
      end
    end
    SeoSnapshot.clear_memory!
    SeoSnapshot.pinned { assert_equal 2, SeoSnapshot.read.fetch("source_shop_count") }
  end

  test "readers keep using old data while refresh prepares new data outside load lock" do
    first, second = generation(1), generation(2)
    SeoSnapshot.publish(first)
    entered, release = Queue.new, Queue.new
    original = SeoSnapshot.method(:freeze_tree)
    publisher = nil
    replace_method(SeoSnapshot, :freeze_tree, ->(value) {
      if value.equal?(second)
        entered << true
        release.pop
      end
      original.call(value)
    }) do
      publisher = Thread.new do
        Thread.current[:seo_snapshot_directory] = @directory
        SeoSnapshot.publish(second)
      end
      Timeout.timeout(5) { entered.pop }
      Timeout.timeout(2) { SeoSnapshot.pinned { assert_same first, SeoSnapshot.read } }
      release << true
      publisher.value
    end
    SeoSnapshot.pinned { assert_same second, SeoSnapshot.read }
  ensure
    release << true if release
    publisher&.join(2)
  end

  test "failed atomic replacement preserves previous memory and disk generation" do
    first = generation(1)
    SeoSnapshot.publish(first)
    replace_method(File, :rename, ->(*) { raise Errno::EACCES }) do
      assert_raises(Errno::EACCES) { SeoSnapshot.publish(generation(2)) }
    end
    SeoSnapshot.pinned { assert_same first, SeoSnapshot.read }
    SeoSnapshot.clear_memory!
    SeoSnapshot.pinned { assert_equal 1, SeoSnapshot.read.fetch("source_shop_count") }
  end

  test "publication streams the same Marshal bytes and deeply freezes new shallow frozen containers" do
    data = generation(2)
    child = "mutable child".dup
    data.fetch("sections")[:catalog_rows] = [{ label: child }].freeze
    expected = Marshal.dump(data)
    original = Marshal.method(:dump)
    test_case = self
    replace_method(Marshal, :dump, ->(object, *args) {
      test_case.assert args.first.respond_to?(:write), "a full-size intermediate Marshal string must not be allocated"
      original.call(object, *args)
    }) { SeoSnapshot.publish(data) }
    assert_equal expected, Zlib::GzipReader.open(SeoSnapshot.path, &:read).b
    assert child.frozen?
    SeoSnapshot.clear_memory!
    SeoSnapshot.pinned { assert_equal [{ label: "mutable child" }], SeoSnapshot.read.fetch("sections").fetch(:catalog_rows) }
  end

  test "cooperative writer preserves bytes and return values while bounding checkpoint frequency" do
    sink = StringIO.new("".b)
    checkpoints = 0
    budget = Object.new
    budget.define_singleton_method(:checkpoint) { checkpoints += 1 }
    Thread.current[:seo_refresh_budget] = budget
    writer = SeoSnapshot::CooperativeWriter.new(sink)
    assert_equal 1024, writer.write("x" * 1024)
    assert_equal 0, checkpoints
    63.times { writer.write("x" * 1024) }
    assert_equal 1, checkpoints
    assert_equal "x" * 65_536, sink.string
    data = Array.new(5_000) { |i| [i, "payload#{i}"] }
    second = StringIO.new("".b)
    Marshal.dump(data, SeoSnapshot::CooperativeWriter.new(second))
    assert_equal Marshal.dump(data), second.string
    assert_operator checkpoints, :>, 1
  ensure
    Thread.current[:seo_refresh_budget] = nil
  end

  test "invalid completed sections cannot replace the last normal generation" do
    first = generation(1)
    SeoSnapshot.publish(first)
    [nil, { "region" => {} }, { "region" => { "broken" => { "count" => 2, "ids" => [1], "facets" => {} } }, "station" => {} }].each do |invalid|
      broken = generation(2)
      broken["sections"][:geography] = invalid
      assert_raises(SeoSnapshot::Unavailable) { SeoSnapshot.publish(broken) }
    end
    broken = generation(2)
    broken["sections"][:sitemap_pages] = ["<urlset>truncated"]
    assert_raises(SeoSnapshot::Unavailable) { SeoSnapshot.publish(broken) }
    SeoSnapshot.clear_memory!
    SeoSnapshot.pinned { assert_equal 1, SeoSnapshot.read.fetch("source_shop_count") }
  end

  private

  def replace_method(target, name, replacement)
    original = target.method(name)
    private_method = target.singleton_class.private_method_defined?(name)
    target.define_singleton_method(name, replacement)
    yield
  ensure
    target.define_singleton_method(name, original)
    target.singleton_class.send(:private, name) if private_method
  end

  def generation(count)
    { "version" => SeoSnapshot::VERSION, "source_started_at" => Time.current.utc,
      "built_at" => Time.current.utc, "source_shop_count" => count, "source_rows_digest" => "a" * 64,
      "sections" => SeoSnapshot::REQUIRED_SECTIONS.to_h { |section| [section, {}] }.merge(
        area_master: [], catalog_rows: [], geography: { "region" => {}, "station" => {} },
        index_policy: { "verified_ids" => [], "reviews" => {} },
        sitemap_index: %(<sitemapindex xmlns="#{PublicSitemap::NAMESPACE}"/>),
        sitemap_pages: [ %(<urlset xmlns="#{PublicSitemap::NAMESPACE}"/>) ], sitemap_facets: []) }
  end
end
