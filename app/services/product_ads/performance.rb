module ProductAds
  class Performance
    def initialize(ad, days: 30, product_ids: nil)
      @ad = ad
      @product_ids = product_ids
      @since = days.days.ago.to_date
    end

    def metrics(nodes: nil, placement: nil, device: nil, global: false)
      rows = AdDailyMetric.where(day: @since..Date.current)
      rows = global ? rows.where(ad_product_id: @ad.ad_candidates.select(:ad_product_id)) : rows.where(affiliate_ad: @ad)
      rows = rows.where(ad_product_id: @product_ids) if @product_ids
      rows = rows.where(placement: placement, device: device) if placement && device
      rows = rows.where(level: nodes.map(&:first), context_key: nodes.map(&:last)) if nodes
      rows.group(:ad_product_id, :level, :context_key).pluck(:ad_product_id, :level, :context_key, Arel.sql("SUM(impressions)"), Arel.sql("SUM(viewed)"), Arel.sql("SUM(clicks)")).to_h do |product, level, key, shown, viewed, clicks|
        [[product, level, key], { impressions: shown, viewed: viewed, clicks: clicks }]
      end
    end

    def conversions
      @conversions ||= begin
        scope = AdConversion.where(affiliate_ad: @ad, occurred_at: @since.beginning_of_day..Time.current, currency: "JPY").where.not(status: %w[rejected cancelled])
        scope = scope.where(ad_product_id: @product_ids) if @product_ids
        scope.to_a
      end
    end

    def outcome(product_id, level = "site", key = "all", placement: nil, device: nil, global: false)
      source = if global
        @global_conversions ||= AdConversion.where(occurred_at: @since.beginning_of_day..Time.current, currency: "JPY").where.not(status: %w[rejected cancelled]).where(ad_product_id: @product_ids || @ad.ad_candidates.select(:ad_product_id)).to_a
      else
        conversions
      end
      grouped = if global
        @global_by_product ||= source.group_by(&:ad_product_id)
      else
        @ad_by_product ||= source.group_by(&:ad_product_id)
      end
      rows = grouped.fetch(product_id, []).select do |row|
        (placement.nil? || row.placement == placement) && (device.nil? || row.device == device) &&
          (level == "site" || (level == "page_type" && row.page_type == key) || (level == "category" && row.category_key == key) || (level == "page" && row.page_key == key))
      end
      orders = rows.group_by { |row| [row.provider, row.merchant_id, row.order_id] }.count { |_id, parts| parts.sum(&:quantity).positive? }
      { orders: orders, generated: rows.sum(&:commission).to_f, confirmed: rows.select { |r| r.status == "confirmed" }.sum(&:commission).to_f }
    end
  end
end
