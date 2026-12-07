module AffiliateClicks
  class Destination
    PROVIDERS = %w[custom hotpepper tabelog gurunavi].freeze
    def self.booking_url(shop, provider, hidden_providers: nil)
      return unless PROVIDERS.include?(provider) && shop.approved? && !shop.confirmed_non_smoking?
      return if (hidden_providers || BookingProviderSetting.hidden_providers).intersect?(["all", provider])
      return if provider != "custom" && shop.public_send("hide_#{provider}_booking_button?")
      url = provider == "custom" ? shop.custom_affiliate_url : shop.public_send("#{provider}_affiliate_url").presence || shop.public_send("#{provider}_url")
      url if safe?(url)
    end
    def self.safe?(url)
      return true if url.to_s.match?(%r{\A/(?!/)[^\\\s]*\z})
      uri = URI.parse(url.to_s)
      %w[https http].include?(uri.scheme) && uri.host.present? && uri.userinfo.nil? && !uri.host.end_with?(".local")
    rescue URI::InvalidURIError
      false
    end
    def self.tracking_link?(url)
      host = URI.parse(url.to_s).host.to_s.downcase
      %w[click.linksynergy.com click.linksynergy.jp ad.linksynergy.com ck.jp.ap.valuecommerce.com click.valuecommerce.com t.afi-b.com track.affiliate-b.com px.a8.net].include?(host)
    rescue URI::InvalidURIError
      false
    end
    def self.advertiser(url)
      uri = URI.parse(url)
      query = URI.decode_www_form(uri.query.to_s).to_h
      if ProductAds::Links::HOSTS.include?(uri.host)
        query["mid"].present? ? "linkshare:mid:#{query['mid']}" : "linkshare:offer:#{query['offerid'].presence || 'unknown'}"
      else
        uri.host || "internal"
      end
    end
    def self.token(data)
      Rails.application.message_verifier("affiliate-click").generate(data.stringify_keys, purpose: "click")
    end
    def self.decode(token)
      Rails.application.message_verifier("affiliate-click").verified(token, purpose: "click")
    end
    def self.resolve(data)
      return unless data.is_a?(Hash)
      case data["source"]
      when "shop"
        shop = Shop.approved.find_by(id: data["id"])
        url = booking_url(shop, data["provider"]) if shop
        { destination: url, advertiser: data["provider"], shop_id: shop.id } if url
      when "ad"
        ad = AffiliateAd.active.find_by(id: data["id"])
        { destination: ad.url, advertiser: ad.advertiser_name.presence || "#{ad.key} / #{advertiser(ad.url)}", affiliate_ad_id: ad.id } if ad && !ad.automated? && safe?(ad.url)
      when "exposure"
        exposure = AdExposure.find_by(uid: data["id"])
        return unless exposure && exposure.affiliate_ad.active?
        product = exposure.ad_product
        return if product && !AdProduct.deliverable.where(id: product.id).exists?
        return if product && (!ProductAds::Providers.valid_link?(product) || !ProductAds::Providers.allowed?(product, exposure.affiliate_ad))
        url = product ? product.click_url(exposure.uid) : exposure.affiliate_ad.url
        { destination: url, advertiser: exposure.affiliate_ad.advertiser_name.presence || (product ? (product.provider == "yahoo" ? "yahoo" : "rakuten") : "#{exposure.affiliate_ad.key} / #{advertiser(url)}"), affiliate_ad_id: exposure.affiliate_ad_id,
          ad_product_id: product&.id, exposure_uid: exposure.uid } if safe?(url)
      when "article"
        article = Article.published.find_by(id: data["id"])
        return unless article
        body = article.body.to_s
        urls = body.scan(/\[ad\s+image=[^\]\s]+\s+url=([^\s\]]+)\]/i).flatten
        fragment = Nokogiri::HTML.fragment(body)
        urls += fragment.css("a[href]").select { |a| a["rel"].to_s.split.include?("sponsored") || tracking_link?(a["href"]) }.map { |a| a["href"] }
        urls = urls.map { |value| CGI.unescapeHTML(value.to_s) }
        url = urls.find { |candidate| Digest::SHA256.hexdigest(candidate.to_s) == data["digest"] }
        { destination: url, advertiser: advertiser(url) } if safe?(url)
      end
    end
  end
end
