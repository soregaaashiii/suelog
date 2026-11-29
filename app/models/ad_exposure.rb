class AdExposure < ApplicationRecord
  belongs_to :affiliate_ad
  belongs_to :ad_product, optional: true
  def nodes
    [["site", "all"], ["page_type", page_type], ["category", category_key], ["page", page_key]]
  end
end
