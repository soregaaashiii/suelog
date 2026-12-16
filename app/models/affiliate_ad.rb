# /Users/kawamuratakuya/dev/suelog/app/models/affiliate_ad.rb
class AffiliateAd < ApplicationRecord
  # ActiveStorage（画像アップロード）
  has_one_attached :image

  # バリデーション
  validates :key, presence: true, uniqueness: true
  validates :url, presence: true, unless: :automated?
  before_validation { self.url = "" if automated? && url.nil? }
  has_many :ad_exposures, dependent: :delete_all
  has_many :ad_daily_metrics, dependent: :delete_all
  has_many :ad_conversions, dependent: :nullify
  has_many :ad_candidates, dependent: :destroy
  has_many :ad_products, through: :ad_candidates
  has_many :ad_optimization_runs, dependent: :destroy
  validates :ad_type, inclusion: { in: %w[fixed rakuten_auto yahoo_auto ec_auto] }
  validates :frequency, numericality: { only_integer: true, in: 0..100 }
  validates :priority, numericality: { only_integer: true, in: -100..100 }
  validate :validate_delivery_settings

  def automated? = %w[rakuten_auto yahoo_auto ec_auto].include?(ad_type)
  def product_providers
    return ["linkshare"] if ad_type == "rakuten_auto"
    return ["yahoo"] if ad_type == "yahoo_auto"
    ad_type == "ec_auto" ? Array(settings["providers"]) & %w[linkshare yahoo] : []
  end
  def type_label
    { "fixed" => "通常広告", "rakuten_auto" => "楽天市場・自動最適化広告", "yahoo_auto" => "Yahoo!ショッピング・自動最適化広告", "ec_auto" => "EC横断・自動最適化広告" }[ad_type]
  end
  def type_color = { "fixed" => "#555", "rakuten_auto" => "#b42332", "yahoo_auto" => "#9b2424", "ec_auto" => "#7256a8" }.fetch(ad_type, "#555")
  def settings = ProductAds::Settings.for(self)

  def validate_delivery_settings
    { placements: %w[manual footer sidebar], page_types: %w[shop listing article map], devices: %w[desktop mobile] }.each do |field, allowed|
      values = public_send(field)
      values = values.reject(&:blank?) if values.is_a?(Array)
      public_send("#{field}=", values)
      errors.add(field, "を選択してください") unless values.is_a?(Array) && values.any? && (values - allowed).empty?
    end
    return unless automated?
    errors.add(:optimization_settings, "はJSONオブジェクトで指定してください") unless optimization_settings.is_a?(Hash)
    values = settings
    %w[ctr cvr rpm].each { |key| errors.add(:base, "評価の重みは0〜100です") unless values["#{key}_weight"].is_a?(Numeric) && values["#{key}_weight"].between?(0, 100) }
    errors.add(:base, "停止比率は0超〜1です") unless values["stop_ratio"].is_a?(Numeric) && values["stop_ratio"].positive? && values["stop_ratio"] <= 1
    %w[winner collecting new].each { |tier| errors.add(:base, "配信割合は0〜100で指定してください") unless values["#{tier}_share"].is_a?(Numeric) && values["#{tier}_share"].between?(0, 100) }
    errors.add(:base, "配信割合の合計は100にしてください") unless %w[winner collecting new].sum { |tier| values["#{tier}_share"].to_f } == 100
    errors.add(:base, "新規商品の配信枠を残してください") unless values["new_share"].to_f >= 5
    errors.add(:base, "評価の重みの合計は100にしてください") unless %w[ctr cvr rpm].sum { |key| values["#{key}_weight"].to_f } == 100
    { "pool_size" => 5..10, "min_impressions" => 50..100_000, "min_viewed" => 10..100_000, "prior_strength" => 10..10_000, "revenue_conversions" => 10..10_000, "mature_conversions" => 30..100_000 }.each do |key, range|
      errors.add(:base, "#{key}が範囲外です") unless values[key].is_a?(Integer) && range.cover?(values[key])
    end
    errors.add(:base, "成果件数のしきい値が逆です") unless values["mature_conversions"].to_i > values["revenue_conversions"].to_i
    errors.add(:base, "利用するECサイトを選択してください") if product_providers.empty?
    { "refresh_hours" => 1..6, "display_count" => 1..3 }.each do |key, range|
      errors.add(:base, "#{key}が範囲外です") unless values[key].is_a?(Integer) && range.cover?(values[key])
    end
    %w[price_min price_max].each do |key|
      errors.add(:base, "価格は0以上の整数です") unless values[key].nil? || (values[key].is_a?(Integer) && values[key] >= 0)
    end
    errors.add(:base, "価格の範囲が逆です") if values["price_min"].is_a?(Integer) && values["price_max"].is_a?(Integer) && values["price_min"] > values["price_max"]
    %w[excluded_keywords excluded_products].each do |key|
      errors.add(:base, "#{key}は文字列の配列です") unless values[key].is_a?(Array) && values[key].size <= 100 && values[key].all? { |v| v.is_a?(String) && v.length <= 200 }
    end
    searches = values["searches"]
    if searches.is_a?(Array)
      searches.each do |search|
        next unless search.is_a?(Hash)
        errors.add(:base, "関連ページ語は80文字以内の配列です") if search.key?("contexts") && (!search["contexts"].is_a?(Array) || search["contexts"].size > 20 || search["contexts"].any? { |v| !v.is_a?(String) || v.length > 80 })
        errors.add(:base, "YahooカテゴリーIDは数字です") if search["yahoo_category_id"].present? && !search["yahoo_category_id"].to_s.match?(/\A[0-9]{1,10}\z/)
      end
    end
    errors.add(:base, "検索条件は1〜10件のキーワード・カテゴリーを指定してください") unless searches.is_a?(Array) && searches.size.between?(1, 10) && searches.all? { |s| s.is_a?(Hash) && s["keyword"].to_s.length.between?(1, 80) && s["category"].to_s.length.between?(1, 80) }
  end

  # スコープ
  scope :active, -> { where(active: true) }

  # 表示用の画像URLを取得
  def display_image_path
    if image.attached?
      Rails.application.routes.url_helpers.url_for(image)
    elsif image_path.present?
      image_path
    else
      nil
    end
  end
end