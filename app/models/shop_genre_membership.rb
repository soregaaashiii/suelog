class ShopGenreMembership < ApplicationRecord
  belongs_to :shop
  belongs_to :genre_node
  validates :source, inclusion: { in: %w[automatic manual] }
end
