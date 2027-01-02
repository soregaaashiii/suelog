require "test_helper"

class PublicStructuredDataTest < ActionDispatch::IntegrationTest
  def data
    css_select('script[type="application/ld+json"]').map { |node| JSON.parse(node.text) }
  end

  test "home identifies actual website and publisher without invented business facts" do
    get root_path, headers: { "User-Agent" => "SuelogTestBot" }
    assert_response :success
    graph = data.find { |row| row["@graph"] }.fetch("@graph")
    assert_equal %w[Organization WebSite], graph.map { |row| row["@type"] }
    assert_equal "吸えログ", graph.last["name"]
    assert_nil graph.first["address"]
    get root_path(q: "test")
    assert_nil data.find { |row| row["@graph"] }
  end

  test "article structured data matches actual content and escapes unsafe headlines" do
    article = Article.create!(title: "案内</script><script>bad()</script>", slug: "schema-safety", summary: "現在の案内", body: "本文", published: true, published_at: 2.days.ago)
    get article_path(article), headers: { "User-Agent" => "SuelogTestBot" }
    assert_response :success
    row = data.find { |value| value["@type"] == "Article" }
    assert_equal article.title, row["headline"]
    assert_equal article.published_at.iso8601, row["datePublished"]
    assert_equal article.updated_at.iso8601, row["dateModified"]
    assert_select "script", text: "bad()", count: 0
    assert_nil row["aggregateRating"]
  end
end
