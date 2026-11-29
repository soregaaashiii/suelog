class AreaLink < ApplicationRecord
  belongs_to :parent, class_name: "AreaNode"
  belongs_to :child, class_name: "AreaNode"
  validates :child_id, uniqueness: { scope: :parent_id }
  validate do
    if parent_id == child_id || AreaClosure.where(ancestor_id: child_id, descendant_id: parent_id).exists?
      errors.add(:parent, "循環する階層は作成できません")
    end
  end
end
