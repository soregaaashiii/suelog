module SearchConsoleApi
  class Scheduler
    def self.start
      return unless Rails.env.production? && Config.ready?
      return if @thread&.alive?
      @thread = Thread.new do
        Thread.current.name = "search-console-sync"
        client = Client.new
        seeded_on = nil
        loop do
          sleep 30
          begin
            Rails.application.executor.wrap do
              # No data fetching or scheduling is performed by the admin GET.
              if seeded_on != Config.available_date
                ActiveRecord::Base.connection_pool.with_connection do
                  SearchConsoleSyncRun.enqueue_days(property: Config.property, search_type: Config.search_type)
                end
                seeded_on = Config.available_date
              end
              SeoRefreshBudget.exclusive do
                SeoRefreshBudget.run do
                  Worker.new(client: client).perform
                  ActiveRecord::Base.connection_pool.with_connection do
                    Rollup.enqueue(property: Config.property, search_type: Config.search_type)
                  end
                end
              end
            end
          rescue StandardError => error
            Rails.logger.warn("[SearchConsoleSync] scheduler_error class=#{error.class.name}")
          end
        end
      end
    end
  end
end
