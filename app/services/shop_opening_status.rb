# frozen_string_literal: true

# Request-local deduplication plus a bounded, process-local minute cache.
# Keys contain the actual schedule and time zone: edits and minute boundaries
# never reuse a stale status. No database/cache-server round trip is introduced.
class ShopOpeningStatus
  COLUMNS = %w[opening_hours_json opening_hours_text holiday_hours_text].freeze
  SHARED_CACHE = ActiveSupport::Cache::MemoryStore.new(size: 16.megabytes)

  def initialize
    @statuses = {}
    now = Time.zone.now
    @cache_context = [now.to_i / 60, Time.zone.name]
    @expires_in = (60 - now.sec).seconds
  end

  def for_shop(shop)
    status(COLUMNS.map { |column| shop.public_send(column) }) { shop.open_now? }
  end

  def for_row(row)
    status(COLUMNS.map { |column| row[column] }) do
      Shop.instantiate(row.slice(*COLUMNS)).open_now?
    end
  end

  private

  def status(schedule)
    @statuses.fetch(schedule) do
      digest = Digest::SHA256.hexdigest(Marshal.dump([*@cache_context, schedule]))
      @statuses[schedule] = SHARED_CACHE.fetch(digest, expires_in: @expires_in) { yield }
    end
  end
end
