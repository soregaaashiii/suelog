module AffiliateClicks
  class Traffic
    CLEAR_BOT = /bot\b|crawler|spider|slurp|facebookexternalhit|bingpreview|twitterbot|embedly|pinterestbot|GPTBot|ClaudeBot/i
    def self.identity(request)
      OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "affiliate:#{Date.current}:#{request.remote_ip}:#{request.user_agent}")
    end
    def self.reasons(request, cookies)
      reasons = []
      reasons << "head" if request.head?
      purpose = %w[Purpose Sec-Purpose X-Purpose X-Sec-Purpose].map { |key| (request.headers || {})[key] }.join(" ")
      destination = (request.headers || {})["Sec-Fetch-Dest"].to_s
      reasons << "non_navigation" if request.get? && destination.present? && destination != "document"
      reasons << "prefetch" if purpose.match?(/prefetch|prerender|preview/i)
      reasons << "explicit_bot" if request.user_agent.to_s.match?(CLEAR_BOT)
      reasons << "administrator" if cookies.signed[:exclude_page_views] == "1" || cookies.signed[:exclude_product_ad_events] == "1"
      reasons << "missing_user_agent" if request.user_agent.blank?
      reasons << "automation_suspected" if request.user_agent.to_s.match?(/headless|selenium|playwright|curl|wget|python|preview/i)
      reasons
    end
    def self.blocked?(reasons) = (reasons & %w[head prefetch explicit_bot non_navigation]).any?
    def self.eligible?(request, cookies) = reasons(request, cookies).empty?
  end
end
