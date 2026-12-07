class AdConversion < ApplicationRecord
  belongs_to :affiliate_ad, optional: true
  belongs_to :ad_product, optional: true
  validates :external_id, :order_id, :merchant_id, :occurred_at, presence: true
  validates :status, inclusion: { in: %w[pending confirmed rejected cancelled] }
  validates :currency, inclusion: { in: ["JPY"] }
  validates :commission, numericality: true
  validates :quantity, numericality: { only_integer: true }
end
