module AffiliateClicks
  class Recorder
    def self.call(destination:, context:, request:, cookies:)
      subject = if destination[:shop_id]
        Shop.find_by(id: destination[:shop_id])
      elsif destination[:affiliate_ad_id]
        AffiliateAd.find_by(id: destination[:affiliate_ad_id])
      end
      if subject
        subject.with_lock { record(destination: destination, context: context, request: request, cookies: cookies) }
      else
        # SQLite serializes writes; a row lock on the article also protects PostgreSQL.
        article = Article.find_by(id: context["id"]) if context["source"] == "article"
        return article.with_lock { record(destination: destination, context: context, request: request, cookies: cookies) } if article
        record(destination: destination, context: context, request: request, cookies: cookies)
      end
    end

    def self.record(destination:, context:, request:, cookies:)
      identity = Traffic.identity(request)
      reasons = Traffic.reasons(request, cookies)
      recent = AffiliateClickEvent.where(identity_hash: identity, created_at: 1.minute.ago..)
      reasons << "duplicate" if recent.where(destination: destination[:destination], forwarded: true).exists?
      reasons << "rapid_clicks" if recent.count >= 20
      blocked = Traffic.blocked?(reasons)
      classification = if blocked then "blocked"
      elsif reasons.include?("administrator") then "administrator"
      elsif reasons.include?("duplicate") then "duplicate"
      elsif reasons.intersect?(%w[automation_suspected rapid_clicks]) then "bot_suspected"
      elsif reasons.include?("missing_user_agent") then "unknown"
      else "estimated_valid"
      end
      event = AffiliateClickEvent.create!(**destination, event_id: SecureRandom.uuid, identity_hash: identity,
        page_path: context["page"].to_s.first(500), placement: context["placement"].to_s.first(80),
        reasons: reasons, classification: classification, forwarded: !blocked, created_at: Time.current)
      if event.classification == "estimated_valid" && event.shop_id
        ShopClick.create!(shop_id: event.shop_id, kind: "affiliate_click")
      end
      event
    end
  end
end
