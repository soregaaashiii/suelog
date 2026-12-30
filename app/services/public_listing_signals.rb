# frozen_string_literal: true

# One bounded refresh shared by every public listing. Requests never aggregate
# the full access history or repeat the global public-shop count.
class PublicListingSignals
  def self.snapshot
    SeoSnapshot.fetch(:listing_signals) { build }
  end

  def self.build(now: Time.current)
    rows = SeoSnapshot.builder.public_rows
    access = {}
    reviews = {}
    rows.map { |row| row.fetch(:id) }.each_slice(SeoSnapshotSource::BATCH_SIZE) do |ids|
      access.merge!(PageView.where(shop_id: ids, is_bot: [false, nil])
        .where(created_at: (now.to_date - (ShopRecommendationScore::ACCESS_DAYS - 1)).beginning_of_day..now)
        .group(:shop_id).count)
      Review.where(shop_id: ids, approved: true).group(:shop_id).pluck(
        :shop_id, Arel.sql("AVG(rating)"), Arel.sql("COUNT(*)"),
        Arel.sql("SUM(CASE WHEN rating >= 4 THEN 1 ELSE 0 END)"),
        Arel.sql("SUM(CASE WHEN TRIM(COALESCE(comment, '')) <> '' THEN 1 ELSE 0 END)"),
        Arel.sql("MAX(created_at)")
      ).each do |id, rating, count, high, comments, latest|
        reviews[id] = { "avg_rating" => rating.to_f, "reviews_count" => count.to_i,
          "high_rating_count" => high.to_i, "comment_count" => comments.to_i, "latest_review_at" => latest }
      end
    end
    { "total" => rows.size, "access" => access, "reviews" => reviews }
  end
end
