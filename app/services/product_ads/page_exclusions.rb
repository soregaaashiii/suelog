module ProductAds
  class PageExclusions
    def self.ids(tokens, context:, request:)
      return [] unless context.is_a?(Hash)
      verifier = Rails.application.message_verifier("product-ad-event")
      uids = Array(tokens).first(64).filter_map do |token|
        next unless token.is_a?(String) && token.bytesize <= 2048
        verifier.verified(token, purpose: "event")
      end
      return [] if uids.empty?
      # Only server-issued exposures from this visitor and this page can exclude products.
      AdExposure.where(uid: uids, identity_hash: Delivery.identity(request),
        page_key: context["page_key"], page_type: context["page_type"])
        .where.not(ad_product_id: nil).distinct.pluck(:ad_product_id)
    end
  end
end
