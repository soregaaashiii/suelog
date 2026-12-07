class AdProduct < ApplicationRecord
  has_many :ad_candidates, dependent: :destroy
  validates :provider, :external_id, :merchant_id, :name, :affiliate_url, presence: true
  validates :currency, inclusion: { in: ["JPY"] }
  validates :price, :review_count, :commission_rate, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :review_rating, numericality: { in: 0..5 }, allow_nil: true
  validates :review_count, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validate :official_link
  validate { errors.add(:commission_source, "に契約値の確認元を記入してください") if commission_rate.present? && commission_source.blank? }
  scope :deliverable, -> { where(active: true, available: true).where("expires_at > ?", Time.current).where.not(image_url: [nil, ""]) }

  def provider_label = provider == "yahoo" ? "Yahoo!ショッピング" : "楽天市場"
  def click_url(uid) = provider == "linkshare" ? ProductAds::Links.with_signature(affiliate_url, uid) : affiliate_url

  def official_link
    errors.add(:affiliate_url, "は選択したECサイトの正規URLを指定してください") unless ProductAds::Providers.valid_link?(self)
    errors.add(:image_url, "はHTTPS画像URLを指定してください") if image_url.present? && !ProductAds::Links.https?(image_url)
  end
end
