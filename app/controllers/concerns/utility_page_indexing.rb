# frozen_string_literal: true

module UtilityPageIndexing
  extend ActiveSupport::Concern
  UTILITY_CONTROLLERS = %w[shop_edit_requests shop_reports].freeze

  included do
    before_action :exclude_utility_page_from_search, if: :utility_search_page?
  end

  private

  def utility_search_page?
    UTILITY_CONTROLLERS.include?(controller_path) || (controller_path == "articles" && action_name == "track_shop_click")
  end

  def exclude_utility_page_from_search
    @seo_noindex = true
    response.set_header("X-Robots-Tag", "noindex, follow")
  end
end
