module ProductAds
  class Optimizer
    def initialize(ad)
      @ad, @config = ad, ad.settings
      @performance = Performance.new(ad)
    end

    def rankings(candidates, nodes: [["site", "all"]], placement: nil, device: nil)
      @performance = Performance.new(@ad, product_ids: candidates.map(&:ad_product_id))
      metrics = @performance.metrics(nodes: nodes, placement: placement, device: device)
      global = @performance.metrics(nodes: [["site", "all"]], global: true)
      metrics.merge!(global)
      totals = candidates.sum { |c| @performance.outcome(c.ad_product_id, global: true)[:orders] }
      confidence = ((totals - @config.fetch("revenue_conversions")).fdiv(@config.fetch("mature_conversions") - @config.fetch("revenue_conversions"))).clamp(0, 1)
      initial = %w[ctr cvr rpm].map { |key| @config.fetch("#{key}_weight").to_f }
      weights = initial.zip([20, 20, 60]).map { |base, mature| base * (1 - confidence) + mature * confidence }
      # When only one ASP exposes product-level revenue, use comparable CTR
      # evidence across EC sites rather than treating unobservable sales as zero.
      provider_orders = candidates.group_by { |c| c.ad_product.provider }.transform_values { |list| list.sum { |c| @performance.outcome(c.ad_product_id, global: true)[:orders] } }
      comparable_revenue = provider_orders.values.all? { |orders| orders >= @config.fetch("revenue_conversions") }
      weights = [100, 0, 0] if provider_orders.size > 1 && !comparable_revenue
      # The article default exploits smoothed earnings per impression once both
      # providers have observable purchase evidence. Missing reports are not zero.
      revenue_first = @config["revenue_first"] == true && comparable_revenue
      weights = [0, 0, 100] if revenue_first
      rows = candidates.map do |candidate|
        ctr, cvr, rpm = 0.02, 0.02, 0.0
        selected = {}
        nodes.each do |level, key|
          data = metrics.fetch([candidate.ad_product_id, level, key], { impressions: 0, viewed: 0, clicks: 0 })
          outcome = @performance.outcome(candidate.ad_product_id, level, key, placement: level == "site" ? nil : placement, device: level == "site" ? nil : device, global: level == "site")
          strength = @config.fetch("prior_strength").to_f
          ctr = (data[:clicks] + ctr * strength) / (data[:impressions] + strength)
          cvr = (outcome[:orders] + cvr * 20) / (data[:clicks] + 20)
          rpm = (outcome[:generated] * 1000 + rpm * strength) / (data[:impressions] + strength)
          selected = data.merge(outcome)
        end
        { candidate: candidate, ctr: ctr, cvr: cvr, rpm: [rpm, 0].max, data: selected, revenue_first: revenue_first }
      end
      ranges = %i[ctr cvr rpm].to_h { |key| [key, rows.map { |r| r[key] }.minmax] }
      rows.each do |row|
        row[:score] = %i[ctr cvr rpm].each_with_index.sum do |key, index|
          low, high = ranges[key]
          normalized = low == high ? 0.5 : (row[key] - low) / (high - low)
          # Revenue evidence only adds a bonus until purchase evidence is sufficient.
          normalized = [normalized, 0.5].max if key != :ctr && totals < @config.fetch("revenue_conversions")
          normalized * weights[index] / 100.0
        end
      end
      rows.sort_by do |row|
        yahoo_tie = @config["revenue_first"] == true && row[:candidate].ad_product.provider == "yahoo" ? 0 : 1
        [-row[:score], yahoo_tie, row[:candidate].id]
      end
    end

    def optimize!
      candidates = @ad.ad_candidates.includes(:ad_product).where.not(control: "paused").where.not(state: "stopped").to_a.select { |c| c.ad_product.active? && c.ad_product.available? && c.ad_product.image_url.present? && c.ad_product.expires_at&.future? && Providers.allowed?(c.ad_product, @ad) }
      ranked = rankings(candidates)
      pool = @config.fetch("pool_size")
      live = ranked.reject { |r| r[:candidate].state == "candidate" }.first(pool)
      if candidates.all? { |candidate| %w[new candidate].include?(candidate.state) } && ranked.all? { |row| row[:data][:impressions].zero? }
        groups = ranked.group_by { |row| row[:candidate].ad_product.category }.values
        live = []
        while live.size < pool && groups.any?(&:any?)
          groups.each { |group| live << group.shift if group.any? && live.size < pool }
        end
      end
      # Keep room for genuinely untested candidates even if mature products fill the pool.
      untested = ranked.select { |row| row[:data][:impressions] < @config.fetch("min_impressions") && row[:candidate].control != "paused" }
      reserve = [(pool * @config.fetch("new_share") / 100.0).ceil, untested.size].min
      if ranked.any? { |row| row[:data][:impressions] >= @config.fetch("min_impressions") } && reserve.positive?
        tests = untested.sort_by { |row| [row[:data][:impressions], -row[:candidate].id] }.first(reserve)
        live = (ranked.reject { |row| tests.include?(row) || untested.include?(row) }.first(pool - reserve) + tests)
        live += ranked.reject { |row| live.include?(row) }.first(pool - live.size)
      end
      pinned = ranked.select { |row| row[:candidate].control == "active" }.first(pool)
      live = (pinned + live.reject { |row| pinned.include?(row) }).first(pool)
      # A new EC provider must have a test seat even when the other EC fills the pool.
      ranked.group_by { |row| row[:candidate].ad_product.provider }.each_value do |rows|
        next if rows.any? { |row| live.include?(row) }
        test = rows.select { |row| row[:data][:impressions] < @config.fetch("min_impressions") }.min_by { |row| row[:data][:impressions] }
        replace = live.reverse.find { |row| row[:candidate].control != "active" }
        live[live.index(replace)] = test if test && replace
      end
      best = live.max_by { |r| r[:ctr] }
      stop_budget = [live.size - 5, 0].max
      ranked.each do |row|
        candidate, data = row.values_at(:candidate, :data)
        sufficient = data[:impressions] >= @config.fetch("min_impressions") && data[:viewed] >= @config.fetch("min_viewed")
        state = sufficient ? "collecting" : "new"
        reason = sufficient ? "統計的な評価を継続" : "最低テスト機会を確保"
        if sufficient && best
          n = data[:impressions] + @config.fetch("prior_strength")
          upper = row[:ctr] + 1.96 * Math.sqrt(row[:ctr] * (1 - row[:ctr]).clamp(0, 1) / n)
          best_n = best[:data][:impressions] + @config.fetch("prior_strength")
          lower = best[:ctr] - 1.96 * Math.sqrt(best[:ctr] * (1 - best[:ctr]).clamp(0, 1) / best_n)
          if !row[:revenue_first] && candidate.control == "auto" && upper < lower * @config.fetch("stop_ratio") && stop_budget.positive? && live.include?(row)
            stop_budget -= 1
            state, reason = "stopped", "十分な表示・視認後、CTRの信頼区間が上位商品を下回った"
          elsif live.first((pool * 0.6).ceil).include?(row)
            state, reason = "winner", "十分な表示・視認を獲得し上位評価"
          end
        end
        state, reason = "candidate", "配信枠の空きを待機" unless live.include?(row) || state == "stopped"
        candidate.update!(state: state, reason: reason, score: row[:score], evaluated_at: Time.current)
      end
      replenish!
      weights = delivery_weights(@ad.ad_candidates.includes(:ad_product).where.not(state: %w[candidate stopped]).where.not(control: "paused").to_a)
      weights.each { |candidate, weight| candidate.update!(delivery_weight: weight) }
      ranked.size
    end

    def replenish!
      all = @ad.ad_candidates.includes(:ad_product).where.not(control: "paused").to_a.select { |c| c.ad_product.active? && c.ad_product.available? && c.ad_product.image_url.present? && c.ad_product.expires_at&.future? && Providers.allowed?(c.ad_product, @ad) }
      active_count = all.count { |c| !%w[candidate stopped].include?(c.state) }
      all.select { |c| c.state == "candidate" }.first([@config.fetch("pool_size") - active_count, 0].max).each { |c| c.update!(state: "new", reason: "停止・在庫切れ商品の代替テスト") }
    end

    def delivery_weights(candidates, ranked: nil)
      return {} if candidates.empty?
      # With insufficient evidence all eligible initial products have equal opportunity.
      return candidates.to_h { |c| [c, 1.0 / candidates.size] } unless @config["revenue_first"] == true || candidates.any? { |c| c.state == "winner" }
      ranked ||= rankings(candidates)
      scores = ranked.to_h { |r| [r[:candidate].id, [r[:score], 0.01].max] }
      groups = candidates.group_by(&:state)
      groups["new"] ||= []
      shares = { "winner" => @config.fetch("winner_share"), "collecting" => @config.fetch("collecting_share"), "new" => @config.fetch("new_share") }
      total = groups.sum { |state, list| list.any? ? shares.fetch(state, 0) : 0 }
      return candidates.to_h { |c| [c, 1.0 / candidates.size] } if total.zero?
      weights = groups.flat_map do |state, list|
        sum = list.sum { |c| state == "winner" ? scores.fetch(c.id) : 1.0 }
        list.map { |c| [c, shares.fetch(state, 0).fdiv(total) * (state == "winner" ? scores.fetch(c.id) : 1.0) / sum] }
      end.to_h
      if @config["revenue_first"] == true
        # Prefer the best EC within each tier, without spending its new-product
        # budget on established products. Ties follow rankings (Yahoo first).
        groups.each_value do |list|
          by_provider = list.group_by { |c| c.ad_product.provider }
          next unless by_provider.size > 1
          best = ranked.find { |row| list.include?(row[:candidate]) }[:candidate].ad_product.provider
          budget = list.sum { |c| weights.fetch(c, 0) }
          exploration = @config.fetch("new_share").fdiv(100)
          by_provider.each do |provider, products|
            share = provider == best ? 1 - exploration : exploration / (by_provider.size - 1)
            current = products.sum { |c| weights.fetch(c, 0) }
            products.each { |c| weights[c] = budget * share * (current.positive? ? weights[c] / current : 1.0 / products.size) }
          end
        end
      end
      # Reserve a provider-level exploration floor, not only a product floor.
      providers = candidates.group_by { |c| c.ad_product.provider }
      if providers.size > 1
        floor = @config.fetch("new_share").fdiv(100 * providers.size)
        providers.each_value do |list|
          next unless list.any? { |c| c.state == "new" }
          share = list.sum { |c| weights.fetch(c, 0) }
          next if share >= floor
          outside = candidates - list
          outside.each { |c| weights[c] *= (1 - floor) / (1 - share) }
          list.each { |c| weights[c] = floor * (share.positive? ? weights[c] / share : 1.0 / list.size) }
        end
      end
      weights
    end
  end
end
