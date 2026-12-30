# frozen_string_literal: true

Rails.application.config.after_initialize do
  if Rails.env.production? && ENV["DATABASE_INTERNAL_HOST"].present?
    ActiveRecord::Base.connection_pool.with_connection do |connection|
      values = connection.select_one("SELECT current_setting('work_mem') AS work_mem, current_setting('maintenance_work_mem') AS maintenance_work_mem, current_setting('jit') AS jit, current_setting('max_parallel_workers_per_gather') AS parallel_gather")
      # Verify only non-secret settings once at process boot, never on requests.
      values["internal_host"] = ActiveRecord::Base.connection_db_config.configuration_hash[:host]
      Rails.logger.info("[DatabaseBudget] #{values.to_json}")
    end
  end
end
