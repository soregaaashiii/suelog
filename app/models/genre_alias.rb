class GenreAlias < ApplicationRecord
  belongs_to :genre_node
  def self.legacy_match(value)
    return if value.blank? || value == "その他"
    find_by(normalized: GenreNode.normalize(value))
  end
  before_validation { self.normalized = GenreNode.normalize(name) }
  validates :name, :normalized, presence: true
  validates :normalized, uniqueness: true
end
