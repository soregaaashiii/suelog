module Areas
  class Graph
    def self.rebuild!
      parents = AreaLink.pluck(:child_id, :parent_id).group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
      memo = {}
      visiting = Set.new
      ancestors = lambda do |id|
        return memo[id] if memo.key?(id)
        raise ArgumentError, "循環するエリア階層です" if visiting.include?(id)
        visiting.add(id)
        memo[id] = ([id] + parents.fetch(id, []).flat_map { |parent| ancestors.call(parent) }).uniq
        visiting.delete(id)
        memo[id]
      end
      rows = AreaNode.pluck(:id).flat_map { |id| ancestors.call(id).map { |ancestor| { ancestor_id: ancestor, descendant_id: id } } }
      AreaClosure.transaction do
        AreaClosure.delete_all
        rows.each_slice(1000) { |batch| AreaClosure.insert_all!(batch) }
      end
    end

    def self.attach(parent, child, navigation: true)
      link = AreaLink.find_or_create_by!(parent: parent, child: child) { |row| row.navigation = navigation }
      ancestors = AreaClosure.where(descendant_id: parent.id).pluck(:ancestor_id) | [parent.id]
      descendants = AreaClosure.where(ancestor_id: child.id).pluck(:descendant_id) | [child.id]
      AreaClosure.insert_all(ancestors.product(descendants).map { |a, d| { ancestor_id: a, descendant_id: d } }, unique_by: [:ancestor_id, :descendant_id])
      AreaClosure.insert_all([{ ancestor_id: child.id, descendant_id: child.id }], unique_by: [:ancestor_id, :descendant_id])
      link
    end
  end
end
