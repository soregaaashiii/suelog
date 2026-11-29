module ProductAds
  class Maintenance
    def self.call(ad, trigger: "scheduled")
      run = nil
      AffiliateAd.order(:id).first.with_lock do
        AdOptimizationRun.where(state: "running").where(created_at: ...30.minutes.ago).update_all(state: "failed", message: "実行期限切れ", finished_at: Time.current)
        if AdOptimizationRun.where(state: "running").exists?
          return ad.ad_optimization_runs.create!(trigger: trigger, state: "skipped", message: "別の更新が実行中です。次回の定期処理で再試行します", finished_at: Time.current)
        end
        run = ad.ad_optimization_runs.create!(trigger: trigger)
      end
      details, errors = {}, []
      if Settings.api_ready?
        begin
          details["products"] = Catalog.new(ad).refresh
        rescue Http::Error, ActiveRecord::RecordInvalid, Nokogiri::XML::SyntaxError, JSON::ParserError, KeyError, ArgumentError => e
          errors << "商品取得失敗（#{e.class.name}）。API権限・設定・在庫取得を確認してください"
        end
      else
        details["catalog"] = "API未設定。確認済みの手動商品を利用"
      end
      if ad.optimization_enabled?
        details["evaluated"] = Optimizer.new(ad).optimize!
      end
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
