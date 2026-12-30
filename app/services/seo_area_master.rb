# frozen_string_literal: true

# Consume existing, reviewed memberships. Never infer or write classifications.
class SeoAreaMaster
  def self.snapshot
    SeoSnapshotCache.fetch("seo-area-master/v1", expires_in: 5.minutes) do
      nodes = AreaNode.active.where(kind: %w[prefecture municipality major station detail]).order(:id).to_a.reject { |node| node.context["merged_into"].present? || node.legacy_key.to_s.start_with?("geo:", "market:") }
      ids = nodes.map(&:id)
      pairs = if ids.empty?
        []
      else
        ShopAreaMembership.joins("INNER JOIN area_closures ON area_closures.descendant_id = shop_area_memberships.area_node_id")
          .where(area_closures: { ancestor_id: ids }).where(shop_id: Shop.approved.select(:id))
          .distinct.pluck("area_closures.ancestor_id", :shop_id)
      end
      memberships = pairs.group_by(&:first).transform_values { |items| items.map(&:last) }
      nodes.filter_map do |node|
        shops = memberships[node.id]
        next if shops.blank?
        kind = node.kind == "station" ? "station" : "region"
        slug = "#{node.kind}-#{node.id}"
        { "kind" => kind, "slug" => slug, "label" => node.name, "aliases" => node.aliases,
          "regions" => [], "master_id" => node.id, "ids" => shops }
      end
    end
  end
end
