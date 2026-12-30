# frozen_string_literal: true

# Consume existing, reviewed memberships. Never infer or write classifications.
class SeoAreaMaster
  def self.snapshot
    SeoSnapshot.fetch(:area_master) do
      nodes = AreaNode.active.where(kind: %w[prefecture municipality major station detail]).order(:id).to_a.reject { |node| node.context["merged_into"].present? || node.legacy_key.to_s.start_with?("geo:", "market:") }
      ids = nodes.map(&:id)
      memberships = SeoSnapshot.builder.memberships(ShopAreaMembership, :area_node_id, AreaClosure, ids)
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
