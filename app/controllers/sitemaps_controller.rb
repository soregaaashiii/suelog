# frozen_string_literal: true

# XML endpoints deliberately bypass HTML browser checks and importmap ETags.
class SitemapsController < ActionController::Base
  around_action :pin_seo_generation
  rescue_from SeoSnapshot::Unavailable, with: :seo_generation_unavailable

  def index
    render_sitemap PublicSitemap.new.index
  end

  def pages
    xml = PublicSitemap.new.pages(params[:bucket].to_i)
    xml ? render_sitemap(xml) : head(:not_found)
  end

  def facets
    xml = PublicSitemap.new.facets(params[:bucket].to_i)
    xml ? render_sitemap(xml) : head(:not_found)
  end

  def records
    xml = PublicSitemap.new.records(params[:kind], params[:bucket].to_i)
    return head :not_found if xml.nil?

    render_sitemap xml
  end

  private

  def pin_seo_generation(&action)
    SeoSnapshot.pinned do
      action.call
      if (generation = SeoSnapshot.current_read)
        response.set_header("X-SEO-Snapshot-At", generation.fetch("built_at").utc.iso8601)
      end
    end
  end

  def seo_generation_unavailable
    response.set_header("Retry-After", "30")
    response.set_header("Cache-Control", "no-store")
    head :service_unavailable
  end

  def render_sitemap(xml)
    expires_in PublicSitemap::CACHE_TTL, public: true
    render body: xml, content_type: "application/xml; charset=utf-8"
  end
end
