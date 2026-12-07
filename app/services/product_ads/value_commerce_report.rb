require "base64"
require "csv"
module ProductAds
  class ValueCommerceReport
    TOKEN = "https://api.valuecommerce.com/auth/v1/affiliate/token/".freeze
    REPORT = "https://api.valuecommerce.com/report/v3/affiliate/transaction/".freeze
    def self.ready?
      %w[VALUECOMMERCE_REPORT_CLIENT_KEY VALUECOMMERCE_REPORT_CLIENT_SECRET VALUECOMMERCE_REPORT_MERCHANT_ID VALUECOMMERCE_PID].all? { |key| ENV[key].present? }
    end

    def self.call
      return 0 unless ready?
      signature = Base64.strict_encode64([ENV.fetch("VALUECOMMERCE_REPORT_CLIENT_KEY"), ENV.fetch("VALUECOMMERCE_REPORT_CLIENT_SECRET")].join("|"))
      auth = JSON.parse(Http.request(TOKEN, params: { grant_type: "client_credentials" }, headers: { "Authorization" => "Bearer #{signature}", "Accept" => "application/json" }))
      credentials = auth.dig("resultSet", "rowData")
      token = credentials.is_a?(Array) ? credentials.first&.fetch("bearer_token", nil) : credentials&.fetch("bearer_token", nil)
      raise Http::Error, "成果APIの認証応答を確認してください" if token.blank?
      rows = {}
      # Order-date overlap updates pending orders; approval-date catches late
      # approvals/rejections of older orders. A bounded request budget avoids loops.
      %w[o a].each do |criteria|
        offset = 0
        20.times do
          payload = JSON.parse(Http.request(REPORT, params: { criteria: criteria, from_date: 5.months.ago.to_date.iso8601, to_date: Date.current.iso8601,
            approval_status: "p,a,c,i", merchant_oid: ENV.fetch("VALUECOMMERCE_REPORT_MERCHANT_ID"), via_vpc: false, limit: 1000, offset: offset },
            headers: { "Authorization" => "Bearer #{token}", "Accept" => "application/json" }))
          result = payload.fetch("resultSet")
          records = result.fetch("rowData")
          raise Http::Error, "成果APIのデータ形式を確認してください" unless records.is_a?(Array)
          records.each do |row|
            next unless row["merchantOid"].to_s == ENV.fetch("VALUECOMMERCE_REPORT_MERCHANT_ID")
            row_id = row.fetch("transactionOid").to_s
            existing = rows[row_id]
            rows[row_id] = row if !existing || existing.fetch("updDate") <= row.fetch("updDate")
          end
          next_offset = result.dig("responseInfo", "nextOffset").to_i
          break if next_offset < 0 || records.size < 1000
          raise Http::Error, "成果APIのページ送りを確認してください" if next_offset <= offset
          offset = next_offset
          raise Http::Error, "成果が処理上限を超えました。取得期間を確認してください" if offset >= 20_000
        end
      end
      return 0 if rows.empty?
      csv = CSV.generate do |out|
        out << %w[external_id order_id merchant_id status currency commission quantity occurred_at source_updated_at]
        rows.each_value do |row|
          status = { "P" => "pending", "A" => "confirmed", "I" => "confirmed", "C" => "rejected" }.fetch(row.fetch("approvalStatus").upcase)
          # Order totals are real ASP measurements. Without a verified product /
          # click identifier they are deliberately left unassigned, never split
          # or estimated across items/pages.
          out << [row.fetch("transactionOid"), row.fetch("transactionOid"), ENV.fetch("VALUECOMMERCE_PID"), status, "JPY", row.fetch("affilPayment"), row.fetch("itemQuantity"),
            Time.find_zone!("Asia/Tokyo").parse(row.fetch("orderDate")).iso8601, Time.find_zone!("Asia/Tokyo").parse(row.fetch("updDate")).iso8601]
        end
      end
      ConversionImport.call(csv, provider: "yahoo")
    rescue KeyError, TypeError, ArgumentError => e
      raise Http::Error, "成果APIの形式を確認してください（#{e.class.name}）"
    end
  end
end
