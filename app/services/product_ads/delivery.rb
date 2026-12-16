module ProductAds
  class Delivery
    def self.identity(request)
      AffiliateClicks::Traffic.identity(request)
    end

    def self.eligible?(request, cookies)
      AffiliateClicks::Traffic.eligible?(request, cookies)
    end

    def initialize(context, request, cookies)
      @context, @request, @cookies = context, request, cookies
      @device = request.user_agent.to_s.match?(/Mobile|Android/i) ? "mobile" : "desktop"
    end

    def serve(ad: nil, exclude_ids: [])
      return unless Settings.enabled? && @context.is_a?(Hash)
      return unless %w[manual footer sidebar].include?(@context["placement"]) && %w[shop listing article map].include?(@context["page_type"])
      ads = AffiliateAd.active.order(priority: :desc, id: :asc)
      ads = ads.where(key: @context["key"]) if @context["key"].present?
      ads = ads.where(id: ad.id) if ad
      preselected = ad.present?
      product = nil
      ad = ads.find do |candidate|
        next false unless candidate.placements.include?(@context["placement"]) && candidate.page_types.include?(@context["page_type"]) && candidate.devices.include?(@device) &&
          (preselected || rand(100) < candidate.frequency) && (candidate.display_keywords.blank? || candidate.display_keywords.split(/[\n,、]+/).any? { |word| text.include?(word.strip.downcase) })
        product = candidate.automated? ? select_product(candidate, exclude_ids: exclude_ids) : nil
        !candidate.automated? || product.present?
      end
      return unless ad
      identity = self.class.identity(@request)
      return if AdExposure.where(identity_hash: identity, created_at: 1.hour.ago..).limit(120).count >= 120
      exposure = AdExposure.create!(uid: SecureRandom.hex(16), affiliate_ad: ad, ad_product: product,
        page_key: @context.fetch("page_key"), page_type: @context.fetch("page_type"), category_key: category,
        placement: @context.fetch("placement"), device: @device, identity_hash: identity,
        eligible: self.class.eligible?(@request, @cookies))
      { ad: ad, product: product, exposure: exposure,
        token: Rails.application.message_verifier("product-ad-event").generate(exposure.uid, expires_in: 24.hours, purpose: "event") }
    end

    def text = [@context["title"], @context["content"], @context["category"]].join(" ").downcase
    def category = "#{@context['page_type']}:#{@context['category']}".first(150)

    def normalized_product_name(name) = name.to_s.unicode_normalize(:nfkc).downcase.gsub(/[[:space:][:punct:]]+/, "")

    def select_product(ad, exclude_ids: [])
      candidates = ad.ad_candidates.enabled.includes(:ad_product).joins(:ad_product).merge(AdProduct.deliverable).where(ad_products: { provider: ad.product_providers }).where.not(ad_product_id: exclude_ids).order(:id).limit(100).to_a.select { |c| Providers.allowed?(c.ad_product, ad) && Providers.valid_link?(c.ad_product) }.first(ad.settings.fetch("pool_size"))
      # The shared catalog covers repeated products across ad keys. Also avoid
      # identical visible names across EC sites without guessing product identity.
      if exclude_ids.any?
        names = AdProduct.where(id: exclude_ids).pluck(:name).map { |name| normalized_product_name(name) }.reject(&:empty?)
        candidates.reject! { |candidate| names.include?(normalized_product_name(candidate.ad_product.name)) }
      end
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
      # Adjust relevance within each state so the exploration budget remains.
      weights.keys.group_by(&:state).each_value do |group|
        budget = group.sum { |candidate| weights[candidate] }
        adjusted = group.to_h do |candidate|
          product = candidate.ad_product
          terms = [product.category, product.keywords].compact.flat_map { |s| s.split(/[\s,、]+/) }
          relevance = terms.any? { |term| term.present? && text.include?(term.downcase) } ? 1.5 : 1.0
          review = product.review_count.to_i > 0 ? 1 + (product.review_rating.to_f / 5.0 * [product.review_count.to_i, 100].min / 100.0 * 0.1) : 1.0
          [candidate, weights[candidate] * relevance * review]
        end
        sum = adjusted.values.sum
        group.each { |candidate| weights[candidate] = budget * adjusted[candidate] / sum } if sum.positive?
      end
      draw = rand * weights.values.sum
      weights.each { |candidate, weight| draw -= weight; return candidate.ad_product if draw <= 0 }
      candidates.last&.ad_product
    end
  end
end
