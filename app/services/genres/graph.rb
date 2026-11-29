module Genres
  class Graph
    def self.rebuild!
      parents = GenreLink.pluck(:child_id, :parent_id).group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
      memo = {}
      visiting = Set.new
      ancestors = lambda do |id|
        return memo[id] if memo.key?(id)
        raise ArgumentError, "循環するジャンル階層です" if visiting.include?(id)
        visiting.add(id)
        memo[id] = ([id] + parents.fetch(id, []).flat_map { |parent| ancestors.call(parent) }).uniq
        visiting.delete(id)
        memo[id]
      end
      ids = GenreNode.pluck(:id)
      ids.each { |id| ancestors.call(id) }
      depths = {}
      depth = ->(id) { depths[id] ||= 1 + parents.fetch(id, []).map { |parent| depth.call(parent) }.max.to_i }
      raise ArgumentError, "ジャンルは最大3階層にしてください" if ids.any? { |id| depth.call(id) > 3 }
      rows = ids.flat_map { |id| ancestors.call(id).map { |ancestor| { ancestor_id: ancestor, descendant_id: id } } }
      GenreClosure.transaction do
        GenreClosure.delete_all
        rows.each_slice(1000) { |batch| GenreClosure.insert_all!(batch) }
      end
    end

    def self.attach(parent, child)
      GenreLink.transaction do
        link = GenreLink.find_or_create_by!(parent: parent, child: child)
        rebuild!
        link
      end
    end
  end
end
