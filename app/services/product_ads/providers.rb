module ProductAds
  # Provider boundary: the optimizer, events and product identity remain shared.
  module Providers
    module_function
    def ready?(provider)
      case provider
      when "linkshare" then Settings.api_ready?
      when "yahoo" then %w[YAHOO_SHOPPING_APP_ID VALUECOMMERCE_SID VALUECOMMERCE_PID].all? { |key| ENV[key].present? }
      else false
      end
    end

    def catalog(provider, ad)
      case provider
      when "linkshare" then Catalog.new(ad)
      when "yahoo" then YahooCatalog.new(ad)
      else raise ArgumentError, "未対応のECサイト"
      end
    end

    def valid_link?(product)
      case product.provider
      when "linkshare" then Links.valid?(product.affiliate_url, merchant_id: product.merchant_id)
      when "yahoo" then yahoo_link?(product.affiliate_url, merchant_id: product.merchant_id)
      else false
      end
    end

    def yahoo_link?(url, merchant_id:)
      return false unless Links.https?(url)
      uri = URI.parse(url)
      query = URI.decode_www_form(uri.query.to_s)
      return false unless query.map(&:first).uniq.size == query.size
      query = query.to_h
      return false unless uri.host == "ck.jp.ap.valuecommerce.com" && uri.path == "/servlet/referral"
      return false unless query["sid"].present? && query["sid"] == ENV["VALUECOMMERCE_SID"] && query["pid"].present? && query["pid"] == ENV["VALUECOMMERCE_PID"] && merchant_id.to_s == query["pid"]
      destination = URI.parse(query["vc_url"].to_s)
      Links.https?(destination.to_s) && %w[store.shopping.yahoo.co.jp shopping.yahoo.co.jp].include?(destination.host)
    rescue URI::InvalidURIError, ArgumentError
      false
    end

    def allowed?(product, ad)
      config = ad.settings
      return false unless ad.product_providers.include?(product.provider)
      return false if config["excluded_products"].include?(product.external_id) || config["excluded_products"].include?("#{product.provider}:#{product.external_id}")
      return false if config["excluded_keywords"].any? { |word| word.present? && [product.name, product.description].join(" ").downcase.include?(word.downcase) }
      return false if config["price_min"] && (product.price.nil? || product.price < config["price_min"])
      return false if config["price_max"] && (product.price.nil? || product.price > config["price_max"])
      true
    end
  end
end
