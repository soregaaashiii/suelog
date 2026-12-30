# frozen_string_literal: true

# Inventory of existing URLs, never inferred from an arbitrary request parameter.
class LegacySeoPages
  def definitions
    @definitions ||= %w[umeda namba].flat_map do |market|
      label = market == "umeda" ? "梅田" : "難波"
      [{ path: "/#{market}", label: "#{label}で喫煙できる店" }] +
        %w[all_smoking separated].map { |kind| { path: "/#{market}/smoking/#{kind}", label: "#{label}の#{kind == 'all_smoking' ? '席で喫煙可' : '喫煙所あり'}の店" } } +
        HomeController::AREA_GENRE_MAP.map { |slug, genre| { path: "/#{market}/genre/#{slug}", label: "#{label}で喫煙できる#{genre[:label]}" } } +
        HomeController::STATION_SLUG_MAP.fetch(market).map { |slug, station| { path: "/#{market}/station/#{slug}", label: "#{station}周辺で喫煙できる店" } }
    end
  end
end
