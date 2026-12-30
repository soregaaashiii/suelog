# Public listing popularity. PageView already deduplicates visitors per shop/day.
# Keep each signal independently aggregated so reviews cannot multiply views.
class ShopRecommendationScore
  ACCESS_POINTS = 1
  HIGH_RATING_POINTS = 10
  COMMENT_POINTS = 20
  ACCESS_DAYS = 30

  def initialize(shop_ids, now: Time.current)
    if SeoSnapshot.strict?
      @access_counts = PublicListingSignals.snapshot.fetch("access")
      return
    end
    @access_counts = PageView.where(shop_id: shop_ids, is_bot: [false, nil])
      .where(created_at: (now.to_date - (ACCESS_DAYS - 1)).beginning_of_day..now)
      .group(:shop_id).count
  end

  def for(shop)
    @access_counts.fetch(shop.id, 0) * ACCESS_POINTS +
      shop[:high_rating_count].to_i * HIGH_RATING_POINTS +
      shop[:comment_count].to_i * COMMENT_POINTS
  end
end
