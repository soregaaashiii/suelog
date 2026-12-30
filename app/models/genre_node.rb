class GenreNode < ApplicationRecord
  after_commit { SeoSnapshot.mark_dirty }

  has_many :genre_aliases, dependent: :delete_all
  has_many :parent_links, class_name: "GenreLink", foreign_key: :child_id, dependent: :delete_all
  has_many :parents, through: :parent_links, source: :parent
  has_many :child_links, class_name: "GenreLink", foreign_key: :parent_id, dependent: :delete_all
  has_many :shop_genre_memberships, dependent: :delete_all
  validates :name, :key, presence: true
  validates :key, uniqueness: true
  validates :priority, numericality: { only_integer: true, in: -1000..1000 }
  scope :active, -> { where(active: true) }
  def self.normalize(value)
    raw = value.to_s.strip
    ShopKeywordSearch.base(raw).presence || (raw.present? ? "raw:#{Digest::SHA256.hexdigest(raw.unicode_normalize(:nfkc))}" : "")
  end
  def refresh_search_text!
    update_column(:search_text, ([name] + genre_aliases.pluck(:name)).map { |value| self.class.normalize(value) }.join("\n"))
  end
  def shop_scope(scope = Shop.public_listing)
    scope.where(id: ShopGenreMembership.where(genre_node_id: GenreClosure.where(ancestor_id: id).select(:descendant_id)).select(:shop_id))
  end
end
