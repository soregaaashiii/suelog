class AreaNode < ApplicationRecord
  after_commit { SeoSnapshot.mark_dirty }

  KINDS = %w[region prefecture municipality major station detail].freeze
  serialize :aliases, coder: JSON
  serialize :context, coder: JSON
  validates :key, :name, presence: true
  validates :key, uniqueness: true
  validates :kind, inclusion: { in: KINDS }
  validates :priority, numericality: { only_integer: true, in: -1000..1000 }
  validate { errors.add(:aliases, "は配列で指定してください") unless aliases.is_a?(Array) }
  validate { errors.add(:context, "はオブジェクトで指定してください") unless context.is_a?(Hash) }
  before_validation do
    self.aliases ||= []
    self.context ||= {}
    self.search_text = ShopKeywordSearch.normalize([name, *aliases, context["prefecture"], *Array(context["municipalities"])].join(" "))
  end
  scope :active, -> { where(active: true) }
  has_many :child_links, class_name: "AreaLink", foreign_key: :parent_id, dependent: :delete_all
  has_many :parent_links, class_name: "AreaLink", foreign_key: :child_id, dependent: :delete_all
  has_many :parents, through: :parent_links, source: :parent
  has_many :shop_area_memberships, dependent: :delete_all

  def canonical
    context["merged_into"] ? AreaNode.find(context["merged_into"]) : self
  end

  def label
    return canonical.label if context["merged_into"]
    [context["prefecture"], Array(context["municipalities"]).join("・"), name].reject(&:blank?).uniq.join(" / ")
  end

  def shop_scope(scope = Shop.public_listing)
    return AreaNode.find(context["merged_into"]).shop_scope(scope) if context["merged_into"]
    descendants = AreaClosure.where(ancestor_id: id).select(:descendant_id)
    scope.where(id: ShopAreaMembership.where(area_node_id: descendants).select(:shop_id))
  end
end
