module ProductAds
  class Events
    KINDS = { "display" => [:displayed_at, :impressions], "view" => [:viewed_at, :viewed], "click" => [:clicked_at, :clicks] }.freeze
    def self.record(token:, kind:, request:, cookies:, trusted_click: false)
      return false if kind == "click" && !trusted_click
      return false unless Settings.enabled? && KINDS.key?(kind)
      uid = Rails.application.message_verifier("product-ad-event").verified(token, purpose: "event")
      exposure = AdExposure.find_by(uid: uid)
      return false unless exposure && exposure.identity_hash == Delivery.identity(request)
      return false unless exposure.eligible? && Delivery.eligible?(request, cookies) && exposure.affiliate_ad.active?
      accepted = false
      exposure.with_lock do
        field, metric = KINDS.fetch(kind)
        next if exposure.public_send(field)
        next if kind == "view" && (exposure.displayed_at.nil? || exposure.displayed_at > 1.second.ago)
        if kind == "click"
          recent = AdExposure.where(identity_hash: exposure.identity_hash).where.not(clicked_at: nil)
          next if recent.where(ad_product_id: exposure.ad_product_id, clicked_at: 1.minute.ago..).exists? || recent.where(clicked_at: Time.current.beginning_of_day..).count >= 30
        end
        bump(exposure, :impressions) if kind == "click" && exposure.displayed_at.nil?
        exposure.displayed_at ||= Time.current if kind == "click"
        bump(exposure, metric)
        exposure.update!(field => Time.current)
        accepted = true
      end
      accepted
    end

    def self.bump(exposure, metric)
      exposure.nodes.each do |level, key|
        row = AdDailyMetric.create_or_find_by!(affiliate_ad_id: exposure.affiliate_ad_id, ad_product_id: exposure.ad_product_id || 0,
          day: Date.current, level: level, context_key: key, placement: exposure.placement, device: exposure.device)
        row.increment!(metric)
      end
    end
  end
end
