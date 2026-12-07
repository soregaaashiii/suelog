module ProductAds
  class Maintenance
    def self.call(ad, trigger: "scheduled", report_details: nil)
      run = nil
      AffiliateAd.order(:id).first.with_lock do
        AdOptimizationRun.where(state: "running").where(created_at: ...30.minutes.ago).update_all(state: "failed", message: "実行期限切れ", finished_at: Time.current)
        if AdOptimizationRun.where(state: "running").exists?
          return ad.ad_optimization_runs.create!(trigger: trigger, state: "skipped", message: "別の更新が実行中です。次回の定期処理で再試行します", finished_at: Time.current)
        end
        run = ad.ad_optimization_runs.create!(trigger: trigger)
      end
      details, errors = {}, []
      details["reports"] = report_details if report_details
      errors << "成果API取得失敗。reportsを確認してください" if report_details&.values&.any? { |entry| entry.is_a?(Hash) && entry["error"] }
      ad.product_providers.each do |provider|
        if Providers.ready?(provider)
          begin
            details[provider] = { "products" => Providers.catalog(provider, ad).refresh }
          rescue Http::Error, ActiveRecord::RecordInvalid, Nokogiri::XML::SyntaxError, JSON::ParserError, KeyError, ArgumentError => e
            errors << "#{provider}: 商品取得失敗（#{e.class.name}）。設定・権限を確認してください"
          end
        else
          details[provider] = { "catalog" => "API未設定。確認済みの手動商品を利用" }
          details["catalog"] ||= "API未設定。確認済みの手動商品を利用"
        end
      end
      if ad.optimization_enabled?
        details["evaluated"] = Optimizer.new(ad).optimize!
      end
      details["weights"] = ad.ad_candidates.includes(:ad_product).limit(200).map { |c| { "product_id" => c.ad_product_id, "provider" => c.ad_product.provider, "state" => c.state, "weight" => c.delivery_weight, "reason" => c.reason } }
      run.update!(state: errors.any? ? "partial" : "completed", details: details, message: errors.join(" / "), finished_at: Time.current)
      run
    rescue StandardError => e
      run&.update!(state: "failed", message: "実行失敗（#{e.class.name}）", finished_at: Time.current)
      raise
    end

    def self.import_report!
      url = ENV["LINKSHARE_REPORT_URL"]
      return 0 if url.blank?
      mapping = JSON.parse(ENV.fetch("LINKSHARE_REPORT_COLUMN_MAP", "{}"))
      raise ConversionImport::Error, "レポートの実列名と正規化列名の対応表が必要です" if mapping.empty?
      ConversionImport.call(Http.request(url), mapping: mapping)
    end
  end
end
