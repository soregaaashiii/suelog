module ProductAds
  class YahooCatalog
    ENDPOINT = "https://shopping.yahooapis.jp/ShoppingWebService/V3/itemSearch".freeze
    def initialize(ad)
      @ad = ad
      @pid = ENV.fetch("VALUECOMMERCE_PID")
      @prefix = "https://ck.jp.ap.valuecommerce.com/servlet/referral?sid=#{ENV.fetch('VALUECOMMERCE_SID')}&pid=#{@pid}&vc_url="
    end

    def refresh
      @refreshed = Set.new
      count = 0
      # Refresh existing products by exact code as well as discover candidates. A
      # product missing from search is not assumed sold out: it expires naturally.
      @ad.ad_candidates.joins(:ad_product).where(ad_products: { provider: "yahoo" }).order(Arel.sql("CASE WHEN ad_candidates.state IN ('winner','collecting','new') THEN 0 ELSE 1 END, ad_products.fetched_at ASC")).limit(100).includes(:ad_product).each do |candidate|
        count += refresh_product(candidate.ad_product)
      end
      @ad.settings.fetch("searches").each do |search|
        count += fetch({ query: search.fetch("keyword"), genre_category_id: search["yahoo_category_id"], price_from: @ad.settings["price_min"], price_to: @ad.settings["price_max"], sort: (@ad.ad_optimization_runs.count.even? ? "-review_count" : "-score") }, search)
      end
      @refreshed.size
    end

    def refresh_product(product)
      xml = Http.cached_request("https://shopping.yahooapis.jp/ShoppingWebService/V1/itemLookup", params: { appid: ENV.fetch("YAHOO_SHOPPING_APP_ID"), affiliate_type: "vc", affiliate_id: @prefix,
        itemcode: product.external_id, responsegroup: "large", image_size: 300 })
      doc = Nokogiri::XML(xml) { |config| config.strict.nonet }.remove_namespaces!
      item = doc.at_xpath("/ResultSet/Result/Hit")
      return 0 unless item && item.at_xpath("Code")&.text == product.external_id
      return 0 unless item.at_xpath("Price")&.[]("currency") == "JPY"
      read = ->(path) { item.at_xpath(path)&.text.presence }
      attrs = { affiliate_url: read.call("Url"), item_url: item_url(read.call("Url")), name: read.call("Name"), description: read.call("Description"),
        image_url: read.call("ExImage/Url") || read.call("Image/Medium"), price: read.call("Price"), review_rating: read.call("Review/Rate"), review_count: read.call("Review/Count"),
        available: { "instock" => true, "outofstock" => false }[read.call("Availability")], fetched_at: Time.current, expires_at: 6.hours.from_now }
      product.assign_attributes(attrs)
      return 0 unless Providers.valid_link?(product)
      product.save!
      @refreshed&.add(product.id)
      1
    end

    def fetch(params, search, exact: nil)
      payload = JSON.parse(Http.cached_request(ENDPOINT, params: params.merge(appid: ENV.fetch("YAHOO_SHOPPING_APP_ID"), affiliate_type: "vc", affiliate_id: @prefix, results: 10, image_size: 300)))
      raise Http::Error, "Yahoo商品APIの応答を確認してください" unless payload["hits"].is_a?(Array)
      payload["hits"].count do |item|
        next false if item["code"].blank? || (exact && item["code"] != exact)
        product = AdProduct.find_or_initialize_by(provider: "yahoo", merchant_id: @pid, external_id: item["code"])
        product.assign_attributes(sku: item["code"], name: item["name"], description: item["description"], image_url: item.dig("image", "medium"),
          affiliate_url: item["url"], item_url: item_url(item["url"]), price: item["price"], currency: "JPY", category: search.fetch("category"), keywords: ([search.fetch("keyword")] + Array(search["contexts"])).join(" "),
          available: [true, false].include?(item["inStock"]) ? item["inStock"] : nil, review_rating: item.dig("review", "rate"), review_count: item.dig("review", "count"),
          commission_rate: item["affiliateRate"], commission_source: item["affiliateRate"].nil? ? nil : "Yahoo!商品検索API affiliateRate（契約による調整あり）", popularity_rank: nil,
          fetched_at: Time.current, expires_at: 6.hours.from_now)
        next false unless Providers.valid_link?(product)
        product.save!
        @refreshed&.add(product.id)
        @ad.ad_candidates.find_or_create_by!(ad_product: product) if Providers.allowed?(product, @ad)
        true
      end
    end

    def item_url(url)
      URI.decode_www_form(URI.parse(url.to_s).query.to_s).to_h["vc_url"]
    rescue URI::InvalidURIError, ArgumentError
      nil
    end
  end
end
