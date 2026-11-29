class ShopAreaMembership < ApplicationRecord
  belongs_to :shop
  belongs_to :area_node
  validates :source, inclusion: { in: %w[automatic manual] }
end
