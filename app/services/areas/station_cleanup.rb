module Areas
  class StationCleanup
    def self.call(dry_run: false)
      nodes = AreaNode.where(kind: "station").to_a.reject { |n| n.context["merged_into"] }
      plan = []
      known = Hash.new { |h, k| h[k] = [] }
      nodes.each do |node|
        Array(node.context["municipalities"]).each do |city|
          known[[node.context["prefecture"], StationName.locality(city)]] |= [node.name]
        end
      end
      known.transform_values! do |names|
        loop do
          resolved = names.filter_map { |name| StationName.resolve(name, known: names) }.uniq.sort
          break resolved if resolved == names.sort
          names = resolved
        end
      end
      resolved_names = {}
      groups = nodes.group_by do |node|
        names = Array(node.context["municipalities"]).flat_map { |city| known[[node.context["prefecture"], StationName.locality(city)]] }
        name = StationName.resolve(node.name, known: names)
        resolved_names[node.id] = name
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
          name = resolved_names.fetch(target.id)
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
