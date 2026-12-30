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
    clicks = click_counts(ids)
    # Empty approved-review tables must not issue one empty aggregation per
    # public-shop batch. All review values still come from the refresh itself.
    review_ids = Review.where(approved: true).exists? ? ids : []
    review_ids.each_slice(SeoSnapshotSource::BATCH_SIZE) do |batch_ids|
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
    { "total" => rows.size, "access" => access, "reviews" => reviews, "clicks" => clicks }
  end

  def self.click_counts(ids, batch_size: 10_000)
    return {} if ids.empty?
    size = Integer(batch_size)
    raise ArgumentError, "batch size must be positive" unless size.positive?
    ceiling = ShopClick.maximum(:id)
    return {} unless ceiling
    cursor = nil
    counts = Hash.new(0)
    loop do
      events = ShopClick.where("shop_clicks.id <= ?", ceiling)
      events = events.where("shop_clicks.id > ?", cursor) if cursor
      events = events.reorder(id: :asc).limit(size).select(:id, :shop_id)
      # Bound by actual event rows, not gaps in IDs or number of public shops.
      groups = ShopClick.unscoped.from("(#{events.to_sql}) counted_clicks").group("counted_clicks.shop_id").pluck(
        Arel.sql("counted_clicks.shop_id"), Arel.sql("COUNT(*)"), Arel.sql("MAX(counted_clicks.id)")
      )
      break if groups.empty?
      groups.each { |id, count, _last| counts[id.to_i] += count.to_i }
      cursor = groups.map { |_id, _count, last| last.to_i }.max
      break if cursor >= ceiling || groups.sum { |_id, count, _last| count.to_i } < size
    end
    counts.slice(*ids)
  end
end
