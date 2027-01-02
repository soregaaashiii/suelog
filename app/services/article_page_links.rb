# frozen_string_literal: true

# Index stored editorial references, never auto-generated footer recommendations.
class ArticlePageLinks
  def initialize(directory = GeographicDirectory.new)
    @directory = directory
    @facets = GeographicFacets.new(directory)
  end

  def for_shop(shop, limit: 3)
    ids = references.filter_map { |id, refs| id if refs[:shops].include?(shop.id) }
    articles(ids, limit: limit)
  end

  def for_page(entry, facet: nil, limit: 3)
    data = facet ? @facets.stats(entry, facet) : @directory.stats(entry)
    path = facet ? @facets.path(entry, facet) : @directory.path(entry)
    for_listing(path: path, shop_ids: data.fetch("ids"), descendants: !facet, limit: limit)
  end

  def for_listing(path:, shop_ids:, descendants: false, limit: 3)
    referenced_ids = references.values.flat_map { |refs| refs[:shops] }.uniq.select { |id| shop_ids.include?(id) }
    active_ids = referenced_ids.each_slice(500).flat_map { |ids| Shop.approved.where(id: ids).pluck(:id) }
    ids = references.filter_map do |id, refs|
      page_match = refs[:pages].any? { |target| target == path || (descendants && target.start_with?("#{path}/")) }
      id if page_match || (refs[:shops] & active_ids).any?
    end
    articles(ids, limit: limit)
  end

  def for_article(article, limit: 6)
    refs = references_for(article)
    # Current approval state is rechecked independently of the directory cache.
    rows = Shop.approved.where(id: refs[:shops]).pluck(:id, :address, :nearest_station)
    return [] if rows.empty?
    links = @directory.article_links_for(rows).reject { |link| refs[:pages].include?(link[:path]) }
    pages = ShopDiscoveryPages.new(@directory)
    introduced = rows.map(&:first)
    attribute_links = links.flat_map do |link|
      pages.published_for_base(link[:path]).filter_map do |entry|
        next unless entry[:filter].start_with?("equipment/", "hours/", "budget/")
        matches = introduced.count { |id| pages.ids(entry).include?(id) }
        { path: entry[:path], label: entry[:label], matches: matches } if matches.positive? && !refs[:pages].include?(entry[:path])
      end
    end
    links += attribute_links
    links.uniq { |link| link[:path] }.sort_by { |link| [ -link[:matches], link[:path] ] }.first(limit)
  end

  def references_for(article)
    extract(article.rich_text_body&.body&.to_html.to_s)
  end

  private

  def articles(ids, limit:)
    Article.published.where(id: ids).reorder(published_at: :desc, created_at: :desc, id: :desc).limit(limit).to_a
  end

  def references
    @references ||= SeoSnapshot.fetch(:article_references) do
      result = {}
      Article.published.reorder(nil).in_batches(of: 100) do |batch|
        batch.left_joins(:rich_text_body).pluck("articles.id", "action_text_rich_texts.body").each { |id, body| result[id] = extract(body) }
      end
      result
    end
  end

  def extract(body)
    fragment = Nokogiri::HTML.fragment(body.to_s)
    fragment.css("action-text-attachment[content]").each { |node| node.replace(Nokogiri::HTML.fragment(node["content"].to_s)) }
    fragment.css("script, style").remove
    shops = fragment.text.scan(/\[shop\s+id=(\d+)\]/i).flatten.map(&:to_i)
    pages = []
    fragment.css("a[href]").each do |link|
      path = local_path(link["href"])
      next unless path
      if (match = path.match(%r{\A/shops/(\d+)\z}))
        shops << match[1].to_i
      elsif path.match?(%r{\A/(areas|stations)/[a-z0-9-]+(?:(?:/genre/[a-z0-9-]+(?:/(?:smoking|equipment|hours|budget)/[a-z0-9-]+)?)|(?:/(?:smoking|equipment|hours|budget|chain)/[a-z0-9-]+))?\z})
        pages << path
      end
    end
    { shops: shops.uniq, pages: pages.uniq }
  end

  def local_path(value)
    uri = URI.parse(value.to_s.strip)
    return if uri.userinfo || (uri.host && (uri.host != "suelog.jp" || uri.scheme != "https" || uri.port != 443))
    return if uri.scheme && !uri.host
    uri.path if uri.path&.start_with?("/") && !value.to_s.strip.start_with?("//")
  rescue URI::InvalidURIError
    nil
  end
end
