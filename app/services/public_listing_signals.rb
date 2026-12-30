# frozen_string_literal: true

# One bounded refresh shared by every public listing. Requests never aggregate
# the full access history or repeat the global public-shop count.
class PublicListingSignals
  def self.snapshot
    SeoSnapshot.fetch(:listing_signals) { build }
  end

  def self.build(now: Time.current)
    rows = SeoSnapshot.builder.public_rows
    access = Hash.new(0)
    reviews = {}
    clicks = {}
    # Use the existing partial (created_at, shop_id) index. Shop-ID batches
    # can make PostgreSQL revisit the full history for every batch instead.
    ShopRecommendationScore::ACCESS_DAYS.times do |offset|
      start = (now.to_date - (ShopRecommendationScore::ACCESS_DAYS - 1) + offset).beginning_of_day
      finish = start.tomorrow.beginning_of_day
      range = finish > now ? (start..now) : (start...finish)
      PageView.where(is_bot: [false, nil], created_at: range).where.not(shop_id: nil)
        .group(:shop_id).count.each { |id, count| access[id] += count }
    end
    ids = rows.map { |row| row.fetch(:id) }
    access = access.slice(*ids)
    ids.each_slice(SeoSnapshotSource::BATCH_SIZE) do |batch_ids|
      # Bounded contiguous keys use the existing shop_id index without a huge
      # IN list or a request-time join to the entire click history.
      clicks.merge!(ShopClick.where(shop_id: batch_ids.min..batch_ids.max).group(:shop_id).count)
      Review.where(shop_id: batch_ids, approved: true).group(:shop_id).pluck(
        :shop_id, Arel.sql("AVG(rating)"), Arel.sql("COUNT(*)"),
        Arel.sql("SUM(CASE WHEN rating >= 4 THEN 1 ELSE 0 END)"),
        Arel.sql("SUM(CASE WHEN TRIM(COALESCE(comment, '')) <> '' THEN 1 ELSE 0 END)"),
        Arel.sql("MAX(created_at)")
      ).each do |id, rating, count, high, comments, latest|
        reviews[id] = { "avg_rating" => rating.to_f, "reviews_count" => count.to_i,
          "high_rating_count" => high.to_i, "comment_count" => comments.to_i, "latest_review_at" => latest }
      end
    end
    { "total" => rows.size, "access" => access, "reviews" => reviews, "clicks" => clicks.slice(*ids) }
  end
end
