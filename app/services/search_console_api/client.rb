module SearchConsoleApi
  class Client
    class Failure < StandardError
      attr_reader :status, :retry_after
      def initialize(status: nil, retry_after: nil)
        @status, @retry_after = status, retry_after
        super("Search Console request failed") # Never persist SDK error bodies/credentials.
      end
    end

    def query(property:, search_type:, day:, dimensions:, offset:, limit:)
      api = service
      request = Google::Apis::SearchconsoleV1::SearchAnalyticsQueryRequest.new(
        start_date: day.iso8601, end_date: day.iso8601, dimensions: dimensions,
        type: search_type, data_state: "final", aggregation_type: "byPage", start_row: offset, row_limit: limit)
      Array(api.query_searchanalytic(property, request).rows).map do |row|
        { keys: row.keys, clicks: row.clicks, impressions: row.impressions, position: row.position }
      end
    rescue Google::Apis::Error => error
      retry_after = error.respond_to?(:header) && error.header && error.header["retry-after"]
      raise Failure.new(status: error.status_code, retry_after: retry_after), cause: nil
    rescue IOError, SystemCallError, Timeout::Error
      raise Failure.new, cause: nil
    rescue StandardError => error
      if defined?(Signet::AuthorizationError) && error.is_a?(Signet::AuthorizationError)
        raise Failure.new(status: 401), cause: nil
      end
      raise
    end

    private

    def service
      @service ||= begin
        require "google/apis/searchconsole_v1"
        require "googleauth"
        object = Google::Apis::SearchconsoleV1::SearchConsoleService.new
        object.authorization = if Config.oauth?
          Google::Auth::UserRefreshCredentials.new(client_id: ENV.fetch("GOOGLE_CLIENT_ID"),
            client_secret: ENV.fetch("GOOGLE_CLIENT_SECRET"), refresh_token: ENV.fetch("GOOGLE_REFRESH_TOKEN"),
            scope: [ "https://www.googleapis.com/auth/webmasters.readonly" ])
        else
          File.open(Config.credentials_path, "r") do |file|
            Google::Auth::ServiceAccountCredentials.make_creds(json_key_io: file,
              scope: "https://www.googleapis.com/auth/webmasters.readonly")
          end
        end
        object.client_options.open_timeout_sec = 10
        object.client_options.read_timeout_sec = 30
        object.request_options.retries = 0
        object
      end
    end
  end
end
