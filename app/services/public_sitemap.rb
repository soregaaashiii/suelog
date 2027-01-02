# frozen_string_literal: true

# IDs define stable partitions: adding a shop does not move every following URL.
class PublicSitemap
  include Rails.application.routes.url_helpers

  HOST = "https://suelog.jp"
  NAMESPACE = "http://www.sitemaps.org/schemas/sitemap/0.9"
  BUCKET_SIZE = 1_000
  CACHE_TTL = 5.minutes
  MAX_URLS = 45_000 # Below the protocol 50,000 URL and uncompressed 50MB limits.

  def index
    SeoSnapshot.fetch(:sitemap_index) do
      paths = ["/sitemaps/pages.xml"]
      paths.concat((1...page_chunks.size).map { |bucket| "/sitemaps/pages/#{bucket}.xml" })
      if GeographicFacets.new.all_published.any?
        paths << "/sitemaps/geographic-facets.xml"
        paths.concat((1...facet_chunks.size).map { |bucket| "/sitemaps/geographic-facets/#{bucket}.xml" })
      end
      source = SeoSnapshot.builder
      { "shops" => source.public_rows.map { |row| row.fetch(:id) }, "articles" => ArticlePageLinks.new.send(:references).keys }.each do |kind, ids|
        ids.map { |id| id / BUCKET_SIZE }.uniq.sort.each { |bucket| paths << "/sitemaps/#{kind}/#{bucket}.xml" }
      end
      Nokogiri::XML::Builder.new(encoding: "UTF-8") do |xml|
        xml.sitemapindex(xmlns: NAMESPACE) do
          paths.each { |path| xml.sitemap { xml.loc HOST + path } }
        end
      end.to_xml
    end
  end

  def pages(bucket = 0) = page_chunks[bucket]

  def facets(bucket = 0) = facet_chunks[bucket]

  def page_chunks
    chunks = SeoSnapshot.fetch(:sitemap_pages) do
      paths = [root_path, map_path, articles_path, terms_path, privacy_path, smoking_guide_path, english_smoking_guide_path]
      paths.concat(LegacySeoPages.new.published.map { |entry| entry[:path] })
      directory = GeographicDirectory.new
      paths << statistics_path if directory.published("region").any? || directory.published("station").any?
      paths << geographic_directory_path
      %w[region station].each do |kind|
        paths.concat(directory.published(kind).map { |entry| directory.path(entry) })
      end
      paths.concat(ShopDiscoveryPages.new.published.map { |entry| entry[:path] })
      paths.uniq.each_slice(MAX_URLS).map { |batch| urlset(batch.map { |path| [path, nil] }) }
    end
    chunks.is_a?(Array) ? chunks : [chunks] # Retain prior complete snapshot compatibility.
  end

  def facet_chunks
    chunks = SeoSnapshot.fetch(:sitemap_facets) do
      facets = GeographicFacets.new
      facets.all_published.each_slice(MAX_URLS).map { |batch| urlset(batch.map { |entry, facet| [facets.path(entry, facet), nil] }) }
    end
    chunks.is_a?(Array) ? chunks : [chunks]
  end

  def records(kind, bucket)
    raise ArgumentError, "unsupported sitemap" unless %w[shops articles].include?(kind)

    cached("#{kind}/#{bucket}") do
      scope = kind == "shops" ? Shop.public_listing : Article.published
      range = (bucket * BUCKET_SIZE)...((bucket + 1) * BUCKET_SIZE)
      columns = kind == "shops" ? %i[id updated_at] : %i[slug updated_at]
      entries = scope.where(id: range).reorder(:id).pluck(*columns).map do |identifier, updated_at|
        path = kind == "shops" ? shop_path(identifier) : article_path(identifier)
        [path, updated_at]
      end
      entries.empty? ? nil : urlset(entries)
    end
  end

  private

  def cached(key, &block)
    Rails.cache.fetch("public-sitemap/v8/#{key}", expires_in: CACHE_TTL, skip_nil: true, &block)
  end

  def urlset(entries)
    Nokogiri::XML::Builder.new(encoding: "UTF-8") do |xml|
      xml.urlset(xmlns: NAMESPACE) do
        entries.each do |path, updated_at|
          xml.url do
            xml.loc HOST + path
            xml.lastmod updated_at.iso8601 if updated_at
          end
        end
      end
    end.to_xml
  end
end
