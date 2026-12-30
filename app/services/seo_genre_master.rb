# frozen_string_literal: true

class SeoGenreMaster
  def self.snapshot
    SeoSnapshot.fetch(:genre_master) do
      legacy_names = GeographicFacets::GENRES.values.flat_map { |config| config.fetch("terms") }
      nodes = GenreNode.active.where.not(name: legacy_names).order(:id).pluck(:id, :name)
      memberships = SeoSnapshot.builder.memberships(ShopGenreMembership, :genre_node_id, GenreClosure, nodes.map(&:first))
      nodes.filter_map do |id, name|
        next if memberships[id].blank?
        ["genre-#{id}", { "label" => name, "terms" => [name], "master_id" => id, "ids" => memberships.fetch(id) }]
      end.to_h
    end
  end
end
