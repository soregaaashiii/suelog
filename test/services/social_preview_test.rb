require "test_helper"
require "tmpdir"

class SocialPreviewTest < ActiveSupport::TestCase
  test "offline generation is explicitly bounded and failure preserves complete assets" do
    assert_raises(ArgumentError) { SocialPreview.generate([]) }
    assert_raises(ArgumentError) { SocialPreview.generate(Array.new(51, "/")) }
    assert_raises(ArgumentError) { SocialPreview.generate([ "/panel_8m4k" ]) }
    assert_raises(ArgumentError) { SocialPreview.generate([ "/shops/999999999999999999" ]) }
    assert_nil SocialPreview.title_for("https://attacker.example")
    assert_nil SocialPreview.title_for("/map?key=private")
    Dir.mktmpdir do |dir|
      renderer = ->(_title, file) { file.binwrite("\x89PNG\r\n\x1a\n".b + "test") }
      assert_equal [ "/" ], SocialPreview.generate([ "/" ], directory: dir, renderer: renderer)
      target = Pathname(dir).join(SocialPreview.filename("/"))
      original = target.binread
      assert_raises(RuntimeError) { SocialPreview.generate([ "/" ], directory: dir, renderer: ->(*) { raise "failed" }) }
      assert_equal original, target.binread
      assert_equal [ target.to_s ], Dir.glob("#{dir}/*")
    end
  end
end
