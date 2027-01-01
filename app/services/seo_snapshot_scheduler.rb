# frozen_string_literal: true

module SeoSnapshotScheduler
  def self.start
    return unless Rails.env.production?
    return if @thread&.alive?
    @thread = Thread.new do
      Thread.current.name = "seo-snapshot-refresh"
      loop do
        sleep 30
        begin
          Rails.application.executor.wrap do
            SeoSnapshot.pinned do
              SeoRefreshBudget.exclusive { SeoRefreshBudget.run { SeoSnapshot.refresh! } } if SeoSnapshot.due?
            end
          end
        rescue StandardError => e
          # The complete prior artifact remains usable. Never retry in a request.
          Rails.logger.error("[SeoSnapshot] refresh failed class=#{e.class.name}")
        end
      end
    end
  end
end
