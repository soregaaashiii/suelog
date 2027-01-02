module SearchConsoleApi
  class Config
    def self.enabled? = ENV["SEARCH_CONSOLE_API_ENABLED"] == "true"
    def self.property = ENV["SEARCH_CONSOLE_PROPERTY"].to_s.strip
    def self.credentials_path = ENV["SEARCH_CONSOLE_CREDENTIALS_PATH"].presence || ENV["GOOGLE_APPLICATION_CREDENTIALS"]
    def self.search_type = ENV.fetch("SEARCH_CONSOLE_SEARCH_TYPE", "web")
    def self.available_date = Time.current.in_time_zone("America/Los_Angeles").to_date - 3
    # Reuse the existing fetch_gsc_insights.rb credentials when no key file was
    # selected. An explicitly configured but invalid file must fail closed.
    def self.oauth? = credentials_path.blank? && %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET GOOGLE_REFRESH_TOKEN].all? { |key| ENV[key].present? }
    def self.missing
      values = []
      values << "SEARCH_CONSOLE_PROPERTY" unless [ "sc-domain:suelog.jp", "https://suelog.jp/", "https://suelog.jp" ].include?(property)
      values << "SEARCH_CONSOLE_CREDENTIALS_PATH または既存OAuth設定" unless oauth? || (credentials_path.present? && File.file?(credentials_path) && File.readable?(credentials_path))
      values << "SEARCH_CONSOLE_SEARCH_TYPE" unless %w[web image video news discover googleNews].include?(search_type)
      values
    end
    def self.ready? = enabled? && missing.empty?
  end
end
