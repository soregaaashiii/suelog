class AdCandidate < ApplicationRecord
  belongs_to :affiliate_ad
  belongs_to :ad_product
  validates :state, inclusion: { in: %w[new collecting winner candidate stopped] }
  validates :control, inclusion: { in: %w[auto active paused] }
  scope :enabled, -> { where.not(state: %w[candidate stopped]).where.not(control: "paused") }
end
