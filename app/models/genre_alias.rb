class GenreAlias < ApplicationRecord
  belongs_to :genre_node
  before_validation { self.normalized = GenreNode.normalize(name) }
  validates :name, :normalized, presence: true
  validates :normalized, uniqueness: true
end
