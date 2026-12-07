module ProductAds
  class ScheduledMaintenance
    def self.call(force: false)
      return unless Settings.enabled?
      token = SecureRandom.hex(16)
      lease = AdMaintenanceLease.create_or_find_by!(key: "ec-products")
      acquired = lease.with_lock do
        next false if lease.expires_at&.future?
        lease.update!(token: token, expires_at: 45.minutes.from_now)
        true
      end
      return unless acquired
      begin
        run(force: force, lease: lease, token: token)
      ensure
        AdMaintenanceLease.where(id: lease.id, token: token).update_all(token: nil, expires_at: nil)
      end
    end

    def self.run(force: false, lease:, token:)
      # Shared ASP reports are fetched once per maintenance cycle, not per ad.
      # API cache also bounds repeated scheduler polling when all ads are up-to-date.
      due = AffiliateAd.active.where(ad_type: %w[rakuten_auto yahoo_auto ec_auto]).any? do |ad|
        last = ad.ad_optimization_runs.where.not(state: "skipped").maximum(:created_at)
        force || !last || last <= ad.settings.fetch("refresh_hours").hours.ago
      end
      return unless due
      report_details = {}
      { "linkshare" => -> { Maintenance.import_report! }, "yahoo" => -> { ValueCommerceReport.call } }.each do |provider, import|
        begin
          report_details[provider] = { "imported" => import.call }
        rescue Http::Error, ConversionImport::Error, JSON::ParserError => e
          report_details[provider] = { "error" => e.class.name }
          Rails.logger.error("EC成果更新失敗 provider=#{provider} class=#{e.class.name}")
        end
      end
      AffiliateAd.active.where(ad_type: %w[rakuten_auto yahoo_auto ec_auto]).find_each do |ad|
        latest = ad.ad_optimization_runs.where.not(state: "skipped").maximum(:created_at)
        next if !force && latest && latest > ad.settings.fetch("refresh_hours").hours.ago
        return unless AdMaintenanceLease.where(id: lease.id, token: token).update_all(expires_at: 45.minutes.from_now) == 1
        Maintenance.call(ad, report_details: report_details)
      rescue StandardError => e
        Rails.logger.error("EC広告更新失敗 ad=#{ad.id} class=#{e.class.name}")
      end
    end
  end
end
