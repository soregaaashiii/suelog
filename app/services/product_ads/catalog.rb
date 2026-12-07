module ProductAds
  class Catalog
    def initialize(ad)
      @ad = ad
      @mid = ENV.fetch("LINKSHARE_MERCHANT_ID")
      @headers = { "Authorization" => "Bearer #{ENV.fetch('LINKSHARE_API_TOKEN')}" }
    end

    def refresh
      count = 0
      @ad.settings.fetch("searches").each do |search|
        xml = Http.cached_request("https://api.linksynergy.com/productsearch/1.0", params: { keyword: search.fetch("keyword"), mid: @mid, max: 10, pagenumber: (@ad.ad_optimization_runs.count % 3) + 1 }, headers: @headers)
        doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
        doc.xpath("//item").each do |item|
          next unless item.at_xpath("mid")&.text == @mid
          attrs = parse_item(item, search)
          next if attrs[:currency] != "JPY" || attrs[:external_id].blank? || !Links.valid?(attrs[:affiliate_url], merchant_id: @mid)
          product = AdProduct.find_or_initialize_by(provider: "linkshare", merchant_id: @mid, external_id: attrs.delete(:external_id))
          # LS product search does not document stock, reviews, or a contractual commission rate.
          product.assign_attributes(attrs.merge(available: nil, review_rating: nil, review_count: nil))
          enrich(product)
          product.fetched_at = Time.current
          product.expires_at = 23.5.hours.from_now
          product.save!
          @ad.ad_candidates.find_or_create_by!(ad_product: product) if Providers.allowed?(product, @ad)
          count += 1
        end
      end
      count
    end

    def parse_item(item, search)
      read = ->(path) { item.at_xpath(path)&.text&.strip.presence }
      url = read.call("linkurl")
      price = read.call("saleprice") || read.call("price")
      currency = item.at_xpath("saleprice")&.[]("currency") || item.at_xpath("price")&.[]("currency")
      { external_id: read.call("sku"), sku: read.call("sku"), name: read.call("productname"), affiliate_url: url,
        image_url: read.call("imageurl"), price: price && BigDecimal(price), currency: currency,
        category: search.fetch("category"), keywords: ([search.fetch("keyword")] + Array(search["contexts"])).join(" "), item_url: destination(url), merchant_id: @mid }
    end

    def destination(url)
      URI.decode_www_form(URI(url).query.to_s).to_h["murl"]
    rescue URI::InvalidURIError
      nil
    end

    def enrich(product)
      match = product.item_url.to_s.match(%r{\Ahttps://item\.rakuten\.co\.jp/([a-zA-Z0-9_-]+)/([a-zA-Z0-9_-]+)/?(?:\?.*)?\z})
      code = match ? "#{match[1]}:#{match[2]}" : product.sku.to_s
      return unless code.match?(/\A[a-zA-Z0-9_-]+:[a-zA-Z0-9_-]+\z/) && ENV["RAKUTEN_APPLICATION_ID"].present? && ENV["RAKUTEN_ACCESS_KEY"].present?
      json = JSON.parse(Http.cached_request("https://openapi.rakuten.co.jp/ichibams/api/IchibaItem/Search/20260701",
        params: { applicationId: ENV.fetch("RAKUTEN_APPLICATION_ID"), itemCode: code, format: "json", formatVersion: 2 },
        headers: { "accessKey" => ENV.fetch("RAKUTEN_ACCESS_KEY"), "Origin" => ENV.fetch("RAKUTEN_API_ORIGIN", "https://suelog.jp") }))
      item = json.fetch("Items", []).map { |row| row["Item"] || row }.find { |row| row["itemCode"] == code }
      return unless item
      product.assign_attributes(rakuten_item_code: code, price: item["itemPrice"], available: item.key?("availability") ? item["availability"].to_i == 1 : nil,
        review_rating: item["reviewAverage"], review_count: item["reviewCount"])
      product.image_url = item.dig("mediumImageUrls", 0, "imageUrl") || item["mediumImageUrls"]&.first if product.image_url.blank?
      # affiliateUrl and affiliateRate belong to Rakuten Affiliate, NOT the LS contract. Never substitute.
    end
  end
end
