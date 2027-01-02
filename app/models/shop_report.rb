class ShopReport < ApplicationRecord
  belongs_to :shop
  OBSERVATIONS = [ "席で紙タバコが吸えた", "席で加熱式タバコが吸えた", "喫煙所があった", "この時間は喫煙できなかった", "喫煙条件が変わっていた" ].freeze
  REASONS = (OBSERVATIONS + [ "禁煙になった", "禁煙店になった", "禁煙店だった", "閉店した", "場所が違う", "店名が違う", "その他" ]).freeze
  attr_accessor :visited_on, :website
  validates :reason, inclusion: { in: REASONS, message: "を選択してください" }, on: :create
  validates :reporter_name, length: { maximum: 100, message: "は100文字以内で入力してください" }, on: :create
  validates :detail, length: { maximum: 3000, message: "は3000文字以内で入力してください" }, on: :create
  validate :valid_visit_date, on: :create
  before_create :record_visit_date

  def observation? = OBSERVATIONS.include?(reason)

  def valid_visit_date
    @visit_date = nil
    return if visited_on.blank?
    @visit_date = Date.iso8601(visited_on.to_s)
    errors.add(:visited_on, "は今日以前の日付を入力してください") if @visit_date > Date.current
  rescue Date::Error
    errors.add(:visited_on, "を正しい日付で入力してください")
  end

  def record_visit_date
    self.detail = [ "利用日：#{@visit_date.iso8601}", detail.presence ].compact.join("\n") if @visit_date
  end

  NON_SMOKING_REASONS = {
    "禁煙になった" => "became_non_smoking",
    "禁煙店になった" => "became_non_smoking",
    "禁煙店だった" => "was_non_smoking"
  }.freeze

  def non_smoking_hold_reason
    NON_SMOKING_REASONS[reason.to_s]
  end

  enum :status, { pending: 0, resolved: 1, rejected: 2 }
end
