require "test_helper"

class VisitorGuidesTest < ActionDispatch::IntegrationTest
  test "paired guides have real translated content and reciprocal language signals" do
    [ [ smoking_guide_path, "ja", "喫煙条件の見方" ], [ english_smoking_guide_path, "en", "smoking-friendly" ] ].each do |path, language, heading|
      get path, headers: { "User-Agent" => "SuelogTestBot" }
      assert_response :success
      assert_select "html[lang='#{language}']"
      assert_select "h1", text: /#{heading}/
      assert_select 'link[rel="canonical"]', href: "http://www.example.com#{path}"
      assert_select 'meta[name="robots"][content="index,follow"]'
      assert_select 'link[hreflang="en"][href="https://suelog.jp/en/guide/smoking"]'
      assert_select 'link[hreflang="ja"][href="https://suelog.jp/guide/smoking"]'
      assert_select 'a[href="/map"]'
      data = JSON.parse(css_select('script[type="application/ld+json"]').find { |node| node.text.include?("inLanguage") }.text)
      assert_equal language, data.fetch("inLanguage")
    end
    assert_includes PublicSitemap.new.pages, "https://suelog.jp/en/guide/smoking"
    assert_includes PublicSitemap.new.pages, "https://suelog.jp/guide/smoking"
    get english_smoking_guide_path(q: "anything")
    assert_select 'meta[name="robots"][content="noindex,follow"]'
  end
end
