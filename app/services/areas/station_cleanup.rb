module Areas
  class StationCleanup
    def self.call(dry_run: false)
      nodes = AreaNode.where(kind: "station").to_a.reject { |n| n.context["merged_into"] }
      plan = []
      groups = nodes.group_by do |node|
        name = StationName.extract(node.name)
        unless name
          ending = StationName.ending(node.name)
          known = nodes.select do |other|
            other.id != node.id && StationName.extract(other.name) == other.name &&
              other.context["prefecture"] == node.context["prefecture"] &&
              (Array(other.context["municipalities"]).map { |city| StationName.locality(city) } & Array(node.context["municipalities"]).map { |city| StationName.locality(city) }).any? && ending.end_with?(other.name)
          end
          longest = known.map { |other| other.name.length }.max
          names = known.select { |other| other.name.length == longest }.map(&:name).uniq
          name = names.first if names.one?
        end
        next ["invalid", node.id] unless name
        [node.context["prefecture"], Array(node.context["municipalities"]).map { |city| StationName.locality(city) }.sort.uniq, ShopKeywordSearch.normalize(name)]
      end
      AreaNode.transaction do
        groups.each do |key, rows|
          if key.first == "invalid"
            node = rows.first
            plan << { action: "hide_invalid", id: node.id, name: node.name } if node.active?
            node.update!(active: false) unless dry_run || !node.active?
            next
          end
          target, *duplicates = rows.sort_by { |n| [n.legacy_key.present? ? 0 : 1, StationName.extract(n.name) == n.name ? 0 : 1, n.active? ? 0 : 1, n.id] }
          name = StationName.extract(target.name)
          if name != target.name
            plan << { action: "rename", id: target.id, from: target.name, to: name }
            target.update!(name: name, aliases: ([name] + target.aliases.filter_map { |a| StationName.extract(a) }).uniq) unless dry_run
          end
          duplicates.each do |node|
            plan << { action: "merge", id: node.id, into: target.id, name: node.name }
            next if dry_run
            target.update!(context: target.context.merge("municipalities" => (Array(target.context["municipalities"]) + Array(node.context["municipalities"])).uniq))
            node.parent_links.each do |link|
              next if link.parent_id == target.id
              AreaLink.find_or_create_by!(parent_id: link.parent_id, child_id: target.id) { |row| row.navigation = link.navigation }
            end
            node.update!(context: node.context.merge("merged_into" => target.id))
            # Keep memberships and old IDs for bookmarked search URLs.
            AreaLink.find_or_create_by!(parent_id: target.id, child_id: node.id) { |row| row.navigation = false }
          end
        end
        Graph.rebuild! unless dry_run
      end
      Indexer.clear_cache! unless dry_run
      plan
    end
  end
end
