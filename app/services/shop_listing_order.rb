# The opening-status penalty only breaks ties after the leading ranking fields.
# Keep every candidate tied at the page boundary, then evaluate those schedules.
class ShopListingOrder
  def initialize(sort, recommendation: nil)
    @sort, @recommendation = sort, recommendation
  end

  def prefix(shop)
    confirmed = shop[:confirmed_on_sort].to_i
    rating, reviews = shop[:avg_rating].to_f, shop[:reviews_count].to_i
    leading = [confirmed.zero? ? 1 : 0, -confirmed]
    values = case @sort
    when "rating" then [*leading, -rating, -reviews]
    when "reviews_count" then [*leading, -reviews, -rating]
    when "newest" then [*leading, -shop[:created_at_sort].to_i, -rating, -reviews]
    else [ -(@recommendation&.for(shop) || 0), *leading, -rating, -reviews ]
    end
    [shop[:non_smoking_priority].to_i, *values]
  end

  def candidates(records, limit:)
    # Legacy modes intentionally retain Ruby's existing equal-key ordering.
    # Their non-stable full sort can reorder ties when its input is shortened.
    return records unless @sort == "recommended"
    return records if limit >= records.size
    boundary = prefix(records.min_by(limit) { |shop| prefix(shop) }.last)
    records.select { |shop| (prefix(shop) <=> boundary) <= 0 }
  end

  # Groups ordered strictly before the requested page only contribute to its
  # offset. Their opening status and tie-break order cannot change this page.
  # Keep complete boundary groups, including every tie. Recommended order has
  # an explicit ID tie-break, so reducing its input preserves exact results.
  def window_candidates(records, offset:, per:)
    return [candidates(records, limit: offset + per), 0] unless @sort == "recommended" && offset.positive?
    keyed = records.map { |shop| [prefix(shop), shop] }.sort_by(&:first)
    return [[], records.size] if offset >= keyed.size
    first = keyed.fetch(offset).first
    last = keyed.fetch([offset + per - 1, keyed.size - 1].min).first
    lower = keyed.bsearch_index { |key, _shop| (key <=> first) >= 0 }
    upper = keyed.bsearch_index { |key, _shop| (key <=> last) > 0 } || keyed.size
    [keyed[lower...upper].map(&:last), lower]
  end

  def sort(records, open_now_map:, limit: nil)
    key = lambda do |shop|
      suffix = @sort == "newest" ? [] : [-shop[:created_at_sort].to_i]
      suffix << shop.id if @sort == "recommended"
      [*prefix(shop), open_now_map[shop.id] ? 0 : 1, *suffix]
    end
    return records.min_by(limit, &key) if limit && @sort == "recommended"
    result = records.sort_by(&key)
    limit ? result.first(limit) : result
  end
end
