# frozen_string_literal: true

class SeoGenreMaster
  def self.snapshot
    SeoSnapshotCache.fetch("seo-genre-master/v1", expires_in: 5.minutes) do
      legacy_names = GeographicFacets::GENRES.values.flat_map { |config| config.fetch("terms") }
      nodes = GenreNode.active.where.not(name: legacy_names).order(:id).pluck(:id, :name)
      pairs = ShopGenreMembership.joins("INNER JOIN genre_closures ON genre_closures.descendant_id = shop_genre_memberships.genre_node_id")
        .where(genre_closures: { ancestor_id: nodes.map(&:first) }).where(shop_id: Shop.approved.select(:id))
        .distinct.pluck("genre_closures.ancestor_id", :shop_id)
      memberships = pairs.group_by(&:first).transform_values { |items| items.map(&:last) }
      nodes.filter_map do |id, name|
        next if memberships[id].blank?
        ["genre-#{id}", { "label" => name, "terms" => [name], "master_id" => id, "ids" => memberships.fetch(id) }]
      end.to_h
    end
  end
end
