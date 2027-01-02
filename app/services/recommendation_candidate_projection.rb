# frozen_string_literal: true

# Candidates need match flags and a ranking instant, not display strings. Keep
# all candidates and the existing sort; selected shops are hydrated separately.
class RecommendationCandidateProjection
  LEGACY = %i[id genre genre_other smoking_area last_confirmed_on created_at latitude longitude].freeze

  def self.columns_for(shop, connection:)
    return LEGACY unless connection.adapter_name == "PostgreSQL"

    genres = { genre: shop.genre.to_s.strip, genre_other: shop.genre_other.to_s.strip }
    predicates = genres.filter_map do |column, value|
      "shops.#{column} = #{connection.quote(value)}" unless value.empty?
    end
    genre_match = predicates.empty? ? "FALSE" : "COALESCE((#{predicates.join(' OR ')}), FALSE)"
    smoking_match = if shop.smoking_area.blank? || shop.smoking_area == "unknown"
      "TRUE"
    else
      "COALESCE(shops.smoking_area = #{Integer(Shop.smoking_areas.fetch(shop.smoking_area))}, FALSE)"
    end
    [ :id, Arel.sql("#{genre_match} AS genre_matches"), Arel.sql("#{smoking_match} AS smoking_matches"),
      :last_confirmed_on, Arel.sql("EXTRACT(EPOCH FROM shops.created_at)::double precision AS created_at"),
      :latitude, :longitude ]
  end
end
