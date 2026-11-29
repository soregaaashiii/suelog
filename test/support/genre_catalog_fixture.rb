module GenreCatalogFixture
  def setup_genre_catalog
    ShopGenreMembership.delete_all; GenreClosure.delete_all; GenreLink.delete_all; GenreAlias.delete_all; GenreNode.delete_all
    Genres::Indexer.clear_cache!
    Shop.update_all(approved: false)
    Geocoder.configure(lookup: :test); Geocoder::Lookup::Test.set_default_stub([])
    Genres::Bootstrap.call
  end
  def genre_shop(name, genre:, genre_other: nil, **attrs)
    Shop.create!({ name: name, genre: genre, genre_other: genre_other, address: "大阪府大阪市北区梅田1-1", nearest_station: "東梅田駅", approved: true,
      smoking_area: :all_smoking, smoking_type: :both_ok, last_confirmed_on: Date.current }.merge(attrs))
  end
  def genre_named(name) = GenreAlias.find_by!(normalized: GenreNode.normalize(name)).genre_node
  def category(key) = GenreNode.find_by!(key: "category:#{key}")
end
