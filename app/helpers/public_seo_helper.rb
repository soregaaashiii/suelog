module PublicSeoHelper
  SEO_TRACKING_PARAMS = %w[utm_source utm_medium utm_campaign utm_term utm_content gclid fbclid msclkid].freeze

  def public_seo_noindex?
    return true if @seo_noindex
    request.query_parameters.any? { |key, value| value.present? && !SEO_TRACKING_PARAMS.include?(key) }
  end

  def public_canonical_url(base)
    query = request.query_parameters.reject { |key, _| SEO_TRACKING_PARAMS.include?(key) }
    page = query["page"].to_s
    return base unless page.match?(/\A[1-9][0-9]*\z/) && page.to_i > 1 && (query.keys - %w[page per]).empty?
    uri = URI.parse(base)
    return base unless uri.path == request.path
    values = { page: page.to_i }
    values[:per] = query["per"].to_i if [50, 100].include?(query["per"].to_i)
    uri.query = values.to_query
    uri.to_s
  end
end
