class AffiliateClickEvent < ApplicationRecord
  serialize :reasons, coder: JSON
  scope :estimated_valid, -> { where(classification: "estimated_valid", forwarded: true) }
end
