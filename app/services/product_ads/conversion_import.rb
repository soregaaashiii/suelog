require "csv"
module ProductAds
  class ConversionImport
    class Error < StandardError; end
    REQUIRED = %w[external_id order_id merchant_id status currency commission quantity occurred_at].freeze
    def self.call(csv, mapping: {}, provider: "linkshare")
      raise Error, "未対応のASPです" unless %w[linkshare yahoo].include?(provider)
      raise Error, "CSVは5MB以内です" if csv.bytesize > 5.megabytes
      table = CSV.parse(csv.encode("UTF-8").delete_prefix("\uFEFF"), headers: true)
      raise Error, "CSVは1万行以内です" if table.size > 10_000
      rows = table.map { |row| row.to_h.transform_keys { |key| mapping.fetch(key, key) } }
      raise Error, "必須列が不足しています" unless (REQUIRED - (rows.first&.keys || table.headers || [])).empty?
      records = rows.map do |row|
        raise Error, "未承認の広告主です" unless row["merchant_id"].present? && row["merchant_id"] == ENV[provider == "yahoo" ? "VALUECOMMERCE_PID" : "LINKSHARE_MERCHANT_ID"]
        existing = AdConversion.find_or_initialize_by(provider: provider, external_id: row.fetch("external_id"))
        updated_at = row["source_updated_at"].present? ? Time.iso8601(row["source_updated_at"]) : nil
        if existing.persisted? && existing.source_updated_at && (!updated_at || updated_at < existing.source_updated_at)
          next existing
        end
        if existing.persisted? && [existing.order_id, existing.merchant_id] != row.values_at("order_id", "merchant_id")
          raise Error, "成果IDが別の注文と重複しています"
        end
        attrs = row.slice(*REQUIRED, "sku").merge("commission" => BigDecimal(row.fetch("commission")), "quantity" => Integer(row.fetch("quantity")),
          "occurred_at" => Time.iso8601(row.fetch("occurred_at")), "exposure_uid" => row["u1"].presence,
          "affiliate_ad_id" => nil, "ad_product_id" => nil, "page_key" => nil, "page_type" => nil, "category_key" => nil, "placement" => nil, "device" => nil, "attribution" => "unattributed", "source_updated_at" => updated_at)
        exposure = AdExposure.find_by(uid: row["u1"].presence) if row["u1"].present?
        if provider == "linkshare" && exposure && exposure.eligible? && exposure.clicked_at && exposure.ad_product&.provider == provider && exposure.ad_product&.merchant_id == row["merchant_id"]
          attrs.merge!(exposure.attributes.slice("affiliate_ad_id", "ad_product_id", "page_key", "page_type", "category_key", "placement", "device"))
          attrs["attribution"] = "signature"
        elsif row["u1"].blank? && row["sku"].present?
          products = AdProduct.where(provider: provider, merchant_id: row["merchant_id"], sku: row["sku"]).limit(2).to_a
          if products.one?
            attrs["ad_product_id"], attrs["attribution"] = products.first.id, "product_only"
          end
        end
        raise Error, "報酬額は有限の数値で指定してください" unless attrs["commission"].finite?
        existing.assign_attributes(attrs)
        raise Error, existing.errors.full_messages.join("、") unless existing.valid?
        existing
      end
      raise Error, "CSV内で成果IDが重複しています" unless records.map(&:external_id).uniq.size == records.size
      AdConversion.transaction { records.each(&:save!) }
      records.size
    rescue CSV::MalformedCSVError, EncodingError, ArgumentError, KeyError => e
      raise Error, "CSVの形式・数値・日時を確認してください（#{e.class.name}）"
    end
  end
end
