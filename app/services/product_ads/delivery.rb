module ProductAds
  class Delivery
    def self.identity(request)
      OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "product-ad:#{Date.current}:#{request.remote_ip}:#{request.user_agent}")
    end

    def self.eligible?(request, cookies)
      cookies.signed[:exclude_page_views] != "1" && cookies.signed[:exclude_product_ad_events] != "1" &&
        request.user_agent.present? && !request.user_agent.match?(/bot|crawl|spider|slurp|headless|preview/i)
    end

    def initialize(context, request, cookies)
      @context, @request, @cookies = context, request, cookies
      @device = request.user_agent.to_s.match?(/Mobile|Android/i) ? "mobile" : "desktop"
    end

    def serve
      return unless Settings.enabled? && @context.is_a?(Hash)
      return unless %w[manual footer].include?(@context["placement"]) && %w[shop listing article].include?(@context["page_type"])
      ads = AffiliateAd.active.order(priority: :desc, id: :asc)
      ads = ads.where(key: @context["key"]) if @context["key"].present?
      ad = ads.find do |candidate|
        candidate.placements.include?(@context["placement"]) && candidate.page_types.include?(@context["page_type"]) && candidate.devices.include?(@device) &&
          rand(100) < candidate.frequency && (candidate.display_keywords.blank? || candidate.display_keywords.split(/[\n,、]+/).any? { |word| text.include?(word.strip.downcase) }) &&
          (!candidate.automated? || candidate.ad_candidates.enabled.joins(:ad_product).merge(AdProduct.deliverable).exists?)
      end
      return unless ad
      product = select_product(ad) if ad.automated?
      return if ad.automated? && !product
      identity = self.class.identity(@request)
      return if AdExposure.where(identity_hash: identity, created_at: 1.hour.ago..).count >= 120
      exposure = AdExposure.create!(uid: SecureRandom.hex(16), affiliate_ad: ad, ad_product: product,
        page_key: @context.fetch("page_key"), page_type: @context.fetch("page_type"), category_key: category,
        placement: @context.fetch("placement"), device: @device, identity_hash: identity,
        eligible: self.class.eligible?(@request, @cookies))
      { ad: ad, product: product, exposure: exposure,
        token: Rails.application.message_verifier("product-ad-event").generate(exposure.uid, expires_in: 24.hours, purpose: "event") }
    end

    def text = [@context["title"], @context["content"], @context["category"]].join(" ").downcase
    def category = "#{@context['page_type']}:#{@context['category']}".first(150)

    def select_product(ad)
      candidates = ad.ad_candidates.enabled.includes(:ad_product).joins(:ad_product).merge(AdProduct.deliverable).order(:id).limit(ad.settings.fetch("pool_size")).to_a
      unless ad.optimization_enabled?
        total = candidates.sum(&:delivery_weight)
        draw = rand * (total.positive? ? total : candidates.size)
        candidates.each { |candidate| draw -= total.positive? ? candidate.delivery_weight : 1; return candidate.ad_product if draw <= 0 }
        return candidates.last&.ad_product
      end
      optimizer = Optimizer.new(ad)
      nodes = [["site", "all"], ["page_type", @context["page_type"]], ["category", category], ["page", @context["page_key"]]]
      ranked = optimizer.rankings(candidates, nodes: nodes, placement: @context["placement"], device: @device)
      weights = optimizer.delivery_weights(candidates, ranked: ranked)
      # Context relevance adjusts established winners; exploration retains its guaranteed share.
      winner_total = weights.sum { |candidate, weight| candidate.state == "winner" ? weight : 0 }
      relevant = weights.select { |candidate, _| candidate.state == "winner" }.transform_keys(&:id).transform_values { |weight| weight }
      candidates.each do |candidate|
        next unless relevant.key?(candidate.id)
        terms = [candidate.ad_product.category, candidate.ad_product.keywords].compact.flat_map { |s| s.split(/[\s,、]+/) }
        relevant[candidate.id] *= 1.5 if terms.any? { |term| term.present? && text.include?(term.downcase) }
      end
      relevant_sum = relevant.values.sum
      weights.each { |candidate, _| weights[candidate] = winner_total * relevant[candidate.id] / relevant_sum if relevant.key?(candidate.id) && relevant_sum.positive? }
      draw = rand * weights.values.sum
      weights.each { |candidate, weight| draw -= weight; return candidate.ad_product if draw <= 0 }
      candidates.last&.ad_product
    end
  end
end
