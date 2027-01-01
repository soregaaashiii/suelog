# frozen_string_literal: true

# Consume existing, reviewed memberships. Never infer or write classifications.
class SeoAreaMaster
  def self.snapshot
    SeoSnapshot.fetch(:area_master) do
      nodes = AreaNode.active.where(kind: %w[prefecture municipality major station detail]).order(:id).to_a.reject { |node| node.context["merged_into"].present? || node.legacy_key.to_s.start_with?("geo:", "market:") }
      ids = nodes.map(&:id)
      memberships = SeoSnapshot.builder.memberships(ShopAreaMembership, :area_node_id, AreaClosure, ids)
      municipalities = nodes.select { |node| node.kind == "municipality" }.index_by(&:id)
      station_regions = Hash.new { |hash, id| hash[id] = [] }
      # Reviewed closure memberships, not name matching or guessed geography.
      ids.each_slice(500) do |batch|
        AreaClosure.where(ancestor_id: AreaNode.active.where(kind: "municipality").select(:id), descendant_id: batch).pluck(:ancestor_id, :descendant_id).each do |ancestor, descendant|
          station_regions[descendant] << "municipality-#{ancestor}" if municipalities.key?(ancestor)
        end
      end
      duplicate_names = nodes.group_by { |node| [node.kind, node.name] }.select { |_key, group| group.size > 1 }
      nodes.filter_map do |node|
        shops = memberships[node.id]
        next if shops.blank?
        kind = node.kind == "station" ? "station" : "region"
        slug = "#{node.kind}-#{node.id}"
        label = node.name
        if duplicate_names.key?([node.kind, node.name])
          city_labels = station_regions[node.id].filter_map { |key| municipalities[key.delete_prefix("municipality-").to_i]&.name }
          label = node.label != node.name ? node.label : ([*city_labels, node.name].uniq.join(" / "))
        end
        { "kind" => kind, "slug" => slug, "label" => label, "aliases" => (node.aliases + [node.name]).uniq,
          "regions" => station_regions[node.id], "master_id" => node.id, "ids" => shops }
      end
    end
  end
end
