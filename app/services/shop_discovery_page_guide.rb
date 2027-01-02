# frozen_string_literal: true

# Only existing published destinations in this context or its registered
# hierarchy. An attribute page must not become a list of unrelated cities.
class ShopDiscoveryPageGuide
  def initialize(pages:, entry:)
    @pages, @entry, @directory = pages, entry, pages.directory
  end

  def same_context
    return [] unless @entry[:base]
    @pages.published_for_base(@entry[:base]).reject { |item| item[:path] == @entry[:path] }
  end

  def related_contexts
    node = geographic_entry
    return chain_contexts unless node
    @directory.related(node).filter_map do |related|
      base = @directory.path(related)
      base += "/#{@entry[:context]['genre_key']}" if @entry[:context]["genre_key"]
      target = @pages.definition("#{base}/#{@entry[:filter]}")
      target if target && @pages.snapshot.key?(target[:path]) && @pages.decision(target)[:published]
    end.sort_by { |item| [ -@pages.ids(item).size, item[:path] ] }.first(6)
  end

  def parent_links
    node = geographic_entry
    return [] unless node
    links = []
    if @directory.published?(node)
      links << { label: "#{node.fetch('label')}の店舗一覧", path: @directory.path(node) }
    end
    if (genre = @entry[:context]["genre_key"])
      facets = GeographicFacets.new(@directory)
      facet = facets.definition("genre", genre.delete_prefix("genre/"))
      if facet && facets.decision(node, facet)[:published]
        links << { label: facets.heading(node.fetch("label"), facet), path: facets.path(node, facet) }
      end
    end
    links
  end

  private

  def chain_contexts
    return [] unless @entry[:base].nil? && @entry[:filter].start_with?("chain/")
    @pages.snapshot.each_key.filter_map do |path|
      next unless path.match?(%r{\A/(areas|stations)/[a-z0-9-]+/chain/}) && path.end_with?("/#{@entry[:filter]}")
      target = @pages.definition(path)
      target if target && @pages.decision(target)[:published]
    end.sort_by { |item| [ -@pages.ids(item).size, item[:path] ] }.first(6)
  end

  def geographic_entry
    match = @entry[:base].to_s.match(%r{\A/(areas|stations)/([a-z0-9-]+)})
    @directory.definition(match[1] == "stations" ? "station" : "region", match[2]) if match
  end
end
