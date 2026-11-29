require "uri"
module ProductAds
  class Links
    HOSTS = %w[click.linksynergy.com click.linksynergy.jp ad.linksynergy.com].freeze
    def self.https?(value)
      uri = URI.parse(value.to_s)
      uri.scheme == "https" && uri.host.present? && uri.userinfo.nil? && uri.port == 443
    rescue URI::InvalidURIError
      false
    end
    def self.valid?(value, merchant_id:)
      return false unless https?(value)
      uri = URI.parse(value)
      query = URI.decode_www_form(uri.query.to_s).to_h
      HOSTS.include?(uri.host) && ["/fs-bin/click", "/fs-bin/stat", "/deeplink"].include?(uri.path) && query["id"].present? &&
        (query["mid"].present? ? query["mid"] == merchant_id.to_s : query["offerid"].to_s.match?(/\A[0-9]+(?:\.[0-9]+)*\z/))
    rescue URI::InvalidURIError, ArgumentError
      false
    end
    def self.with_signature(url, uid)
      return url unless Settings.signature?
      uri = URI.parse(url)
      raise ArgumentError unless uid.match?(/\A[a-zA-Z0-9]{1,72}\z/)
      query = uri.query.to_s.split("&").reject { |part| URI.decode_www_form_component(part.split("=", 2).first) == "u1" }
      uri.query = (query + ["u1=#{uid}"]).join("&")
      uri.to_s
    end
  end
end
