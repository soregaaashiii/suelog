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
  validates :ad_type, inclusion: { in: %w[fixed rakuten_auto] }
  validates :frequency, numericality: { only_integer: true, in: 0..100 }
  validates :priority, numericality: { only_integer: true, in: -100..100 }
  validate :validate_delivery_settings

  def automated? = ad_type == "rakuten_auto"
  def settings = ProductAds::Settings.for(self)

  def validate_delivery_settings
    { placements: %w[manual footer], page_types: %w[shop listing article], devices: %w[desktop mobile] }.each do |field, allowed|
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
    searches = values["searches"]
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