# frozen_string_literal: true

class ShopDiscoveryController < HomeController
  def show
    set_default_page_meta!
    @discovery_pages = ShopDiscoveryPages.new
    @discovery_page = @discovery_pages.definition(request.path)
    raise ActionController::RoutingError, "Not Found" unless @discovery_page
    @geographic_scope = @discovery_pages.scope(@discovery_page)
    raise ActionController::RoutingError, "Not Found" unless @geographic_scope.exists?
    @forced_area_label = @discovery_page[:context].fetch("label") if @discovery_page[:base]
    @search_form_url = @clear_filters_url = request.path
    decision = @discovery_pages.decision(@discovery_page)
    @canonical_url = "https://suelog.jp#{decision[:canonical]}"
    track_page_view
    @seo_publication_ids = @discovery_pages.ids(@discovery_page)
    build_listing!
    generated = @discovery_pages.metadata(@discovery_page, count: @shops_count)
    effective = SeoPageSetting.find_by(path: request.path)&.effective(generated) || generated
    @page_title = effective.fetch(:title)
    @page_description = effective.fetch(:description)
    @page_heading = generated.fetch(:heading)
    @seo_noindex = !decision[:published] || !SeoIndexPolicy.new.eligible?(request.path, count: @shops_count, ids: @seo_publication_ids)
    if !@seo_noindex && request.query_parameters.empty?
      @geographic_articles = ArticlePageLinks.new(@discovery_pages.directory).for_listing(path: request.path, shop_ids: @discovery_pages.current_scope_ids)
    end
    render "home/index"
  end
end
