require "net/http"
require "json"
module ProductAds
  class Http
    class Error < StandardError; end
    HOSTS = %w[api.linksynergy.com openapi.rakuten.co.jp ran-reporting.rakutenmarketing.com shopping.yahooapis.jp api.valuecommerce.com].freeze
    def self.cached_request(url, params: {}, headers: {})
      key = Digest::SHA256.hexdigest(JSON.generate([url, params, headers]))
      Rails.cache.fetch(["product-ads-api-v1", key], expires_in: 30.minutes) { request(url, params: params, headers: headers) }
    end
    def self.request(url, params: {}, headers: {}, method: :get, body: nil)
      uri = URI(url)
      raise Error, "許可されていないAPI接続先" unless uri.scheme == "https" && HOSTS.include?(uri.host) && uri.port == 443 && uri.userinfo.nil?
      uri.query = URI.encode_www_form(URI.decode_www_form(uri.query.to_s) + params.compact.to_a)
      attempts = 0
      begin
        # At most 30 calls/min per worker; provider limit is 100/min. Maintenance is single-flight.
        sleep 2 unless Rails.env.test?
        http = Net::HTTP.new(uri.host, 443)
        http.use_ssl = true
        http.open_timeout = 5
        http.read_timeout = 15
        request = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri, headers)
        request.body = JSON.generate(body) if body
        response = http.request(request)
        code = response.code.to_i
        if code == 429 || code >= 500
          attempts += 1
          raise Error, "API一時エラー（#{code}）" if attempts >= 3
          sleep [response["Retry-After"].to_i, 2**attempts].max.clamp(1, 30) unless Rails.env.test?
          next_response = true
        elsif code.between?(200, 299)
          raise Error, "APIレスポンスが大きすぎます" if response.body.bytesize > 5.megabytes
          return response.body
        else
          raise Error, "API認証・契約・リクエストを確認してください（#{code}）"
        end
      rescue Timeout::Error, IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError
        attempts += 1
        raise Error, "API接続に失敗しました" if attempts >= 3
        sleep 2**attempts unless Rails.env.test?
        next_response = true
      end while next_response
    rescue Timeout::Error, IOError, SystemCallError, OpenSSL::SSL::SSLError
      raise Error, "API接続に失敗しました。次回定期実行で再試行します"
    end
  end
end
