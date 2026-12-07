module Admin
  module QueryProfiling
    extend ActiveSupport::Concern
    included do
      around_action :profile_slow_admin_queries
    end

    private

    def profile_slow_admin_queries
      samples = []
      request_thread = Thread.current
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*args|
        next unless Thread.current == request_thread
        event = ActiveSupport::Notifications::Event.new(*args)
        next if event.payload[:cached] || event.payload[:name] == "SCHEMA"
        samples << [event.payload[:name], event.duration.round(1)]
      end
      yield
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      # No query text, binds, params, identities or credentials in diagnostics.
      Rails.logger.info("[admin_query_profile] #{ { controller: controller_path, action: action_name, total_ms: (elapsed * 1000).round, queries: samples.sort_by { |_, ms| -ms }.first(10) }.to_json }") if elapsed >= 2
    end
  end
end
