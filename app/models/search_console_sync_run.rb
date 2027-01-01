class SearchConsoleSyncRun < ApplicationRecord
  belongs_to :search_console_import, optional: true
  STATES = %w[pending running retry_wait blocked failed completed].freeze
  validates :state, inclusion: { in: STATES }
  validates :kind, inclusion: { in: %w[daily rollup] }
  validates :search_type, inclusion: { in: %w[web image video news discover googleNews] }
  validates :property, :data_date, :sync_key, presence: true

  def self.enqueue_days(property:, search_type: "web", finish: SearchConsoleApi::Config.available_date, days: 56)
    raise ArgumentError, "invalid history length" unless days.between?(1,90)
    now = Time.current
    rows = days.times.map do |offset|
      day = finish - offset
      { sync_key: Digest::SHA256.hexdigest(["daily",property,search_type,day.iso8601].to_json), property: property,
        search_type: search_type, data_date: day, created_at: now, updated_at: now }
    end
    insert_all(rows, unique_by: :index_search_console_sync_runs_on_sync_key)
  end

  def resume!
    with_lock do
      raise ArgumentError, "sync still running" if state == "running" && lease_until && lease_until > Time.current
      raise ArgumentError, "completed sync requires an explicit refetch" if state == "completed"
      update!(state: "pending", attempts: 0, error_code: nil, next_attempt_at: nil, lease_token: nil, lease_until: nil)
    end
  end

  def refetch!
    with_lock do
      raise ArgumentError, "sync still running" if state == "running" && lease_until && lease_until > Time.current
      # Keep the previous completed import immutable and visible until replacement.
      update!(state: "pending", phase: kind == "rollup" ? "current_pages" : "pages", next_row: 0, cursor: nil, attempts: 0,
        search_console_import_id: nil, statistics: {}, error_code: nil, next_attempt_at: nil,
        lease_token: nil, lease_until: nil, started_at: nil, finished_at: nil)
    end
  end
end
