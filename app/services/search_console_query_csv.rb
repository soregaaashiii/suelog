# frozen_string_literal: true

require "csv"
require "uri"
require "set"

# Official query exports (5 columns) or a page/query export (6 columns).
# A query-only export does not establish which page ranked for the query.
class SearchConsoleQueryCsv
  HEADERS = SearchConsoleCsvImporter::HEADERS.except(:url).merge(
    query: ["上位のクエリ", "クエリ", "Top queries", "Query", "Queries"],
    url: SearchConsoleCsvImporter::HEADERS.fetch(:url)).freeze

  def initialize(file, catalog: SearchConsolePageCatalog.new)
    @file, @catalog = file, catalog
  end

  def parse
    return [[], nil] unless @file.respond_to?(:read)
    @file.rewind if @file.respond_to?(:rewind)
    data = @file.read(SearchConsoleCsvImporter::MAX_BYTES + 1).force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF")
    invalid!("クエリCSVはUTF-8形式・5MB以下にしてください。") if data.bytesize > SearchConsoleCsvImporter::MAX_BYTES || !data.valid_encoding? || data.include?("\0")
    csv = CSV.new(data, headers: true, skip_blanks: true)
    first = csv.shift
    invalid!("クエリCSVにデータがありません。") unless first
    headers = first.headers.map { |h| h.to_s.strip }
    cols = HEADERS.transform_values { |names| headers.index { |h| names.any? { |name| name.casecmp?(h) } } }
    required = %i[query clicks impressions ctr position]
    unless required.all? { |key| cols[key] } && headers.uniq.length == headers.length && headers.length == (cols[:url] ? 6 : 5)
      invalid!("クエリCSVはクエリ・クリック数・表示回数・CTR・掲載順位の5列（ページ付きは6列）にしてください。")
    end
    rows, seen, total = [], Set.new, 0
    consume = lambda do |row|
      total += 1
      invalid!("クエリCSVは50,000行以下にしてください。") if total > SearchConsoleCsvImporter::MAX_ROWS
      invalid!("クエリCSVの列数が正しくありません。") unless row.fields.length == headers.length
      values = cols.transform_values { |index| index ? row.fields[index].to_s.strip : nil }
      query = values[:query].to_s.squish
      clicks = integer(values[:clicks]); impressions = integer(values[:impressions])
      ctr = decimal(values[:ctr].to_s.delete_suffix("%")); position = decimal(values[:position])
      unless query.present? && query.length <= 2000 && clicks && impressions && clicks <= impressions && ctr&.between?(0, 100) && position && (impressions.zero? ? position >= 0 : position > 0)
        invalid!("クエリCSVのクエリ・数値を確認してください。")
      end
      path = nil
      if cols[:url]
        uri = URI.parse(values[:url].to_s)
        next unless uri.is_a?(URI::HTTPS) && uri.host == "suelog.jp" && uri.port == 443 && !uri.userinfo && !uri.query && !uri.fragment
        path = uri.path
      end
      invalid!("クエリCSVに同じクエリ・ページの重複があります。") unless seen.add?([query, path])
      rows << { query: query, path: path, clicks: clicks, impressions: impressions, position: impressions.positive? ? position : nil }
    end
    consume.call(first); csv.each { |row| consume.call(row) }
    if cols[:url]
      allowed = @catalog.eligible_paths(rows.map { |row| row[:path] }.uniq)
      rows.select! { |row| allowed.include?(row[:path]) }
    end
    invalid!("クエリCSVに対象となるデータがありません。") if rows.empty?
    [rows, { "total" => total, "matched" => rows.size, "unmatched" => total - rows.size, "page_dimension" => !!cols[:url] }]
  rescue CSV::MalformedCSVError, URI::InvalidURIError, ArgumentError, Encoding::CompatibilityError
    invalid!("クエリCSVを読み込めません。UTF-8形式とURLを確認してください。")
  end

  private

  def integer(value)
    value.to_s.match?(/\A(?:\d{1,15}|\d{1,3}(?:,\d{3}){1,4})\z/) ? value.delete(",").to_i : nil
  end

  def decimal(value)
    value.to_s.match?(/\A\d{1,6}(?:\.\d{1,8})?\z/) ? BigDecimal(value) : nil
  end

  def invalid!(message) = raise(SearchConsoleCsvImporter::InvalidCsv, message)
end
