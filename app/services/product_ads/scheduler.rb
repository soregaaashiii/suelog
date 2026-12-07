module ProductAds
  # One lightweight timer on the existing single-mode Puma. DB maintenance lock
  # also serializes manual/rake runs. Never execute an external API in a request.
  module Scheduler
    def self.running? = @thread&.alive? || false

    def self.start
      return unless ENV["PRODUCT_ADS_SCHEDULER_ENABLED"] == "true"
      return if @thread&.alive?
      @thread = Thread.new do
        Thread.current.name = "ec-ad-maintenance"
        loop do
          sleep 60
          begin
            Rails.application.executor.wrap { ScheduledMaintenance.call }
          rescue StandardError => e
            Rails.logger.error("EC広告スケジューラ失敗 class=#{e.class.name}")
          end
        end
      end
    end
  end
end
