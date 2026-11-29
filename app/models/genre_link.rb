class GenreLink < ApplicationRecord
  belongs_to :parent, class_name: "GenreNode"
  belongs_to :child, class_name: "GenreNode"
  validates :child_id, uniqueness: { scope: :parent_id }
  validate do
    if parent_id == child_id || GenreClosure.exists?(ancestor_id: child_id, descendant_id: parent_id)
      errors.add(:parent, "循環する分類は作成できません")
    end
  end
end
