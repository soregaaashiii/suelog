# frozen_string_literal: true

require "uri"

module ProductionDatabaseUrl
  def self.resolve(url, internal_host = nil)
    return url if internal_host.to_s.empty?
    raise ArgumentError, "invalid internal database hostname" unless internal_host.match?(/\Adpg-[a-z0-9-]+\z/)
    uri = URI.parse(url.to_s)
    raise ArgumentError, "PostgreSQL URL required" unless %w[postgres postgresql].include?(uri.scheme) && uri.host
    userinfo = uri.userinfo
    uri.host = internal_host
    uri.userinfo = userinfo
    uri.to_s
  rescue URI::InvalidURIError
    raise ArgumentError, "invalid PostgreSQL URL"
  end
end
