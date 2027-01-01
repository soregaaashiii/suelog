# frozen_string_literal: true

# Existing market URLs share bounded counts, publication and metadata. No URL is
# inferred from free input, and snapshots never load photos or review records.
class LegacySeoPages
  COLUMNS = %i[id area address nearest_station genre genre_other smoking_area approved on_hold keyword_station_text].freeze

  def definitions
    @definitions ||= %w[umeda namba].flat_map do |market|
      label = market == "umeda" ? "梅田" : "難波"
      common = { market: market, market_label: label }
      [common.merge(path: "/#{market}", label: "#{label}で喫煙できる店", type: "market")] +
        %w[all_smoking separated].map { |kind| common.merge(path: "/#{market}/smoking/#{kind}", label: "#{label}の#{kind == 'all_smoking' ? '席で喫煙可' : '喫煙所あり'}の店", type: "smoking", smoking: kind) } +
        HomeController::AREA_GENRE_MAP.map { |slug, genre| common.merge(path: "/#{market}/genre/#{slug}", label: "#{label}で喫煙できる#{genre[:label]}", type: "genre", terms: genre[:terms]) } +
        HomeController::STATION_SLUG_MAP.fetch(market).map { |slug, station| common.merge(path: "/#{market}/station/#{slug}", label: "#{station}周辺で喫煙できる店", type: "station", station: station) }
    end
  end

  def definition(path) = definitions.find { |entry| entry[:path] == path }

  def snapshot
    @snapshot ||= SeoSnapshot.fetch(:legacy) do
      result = definitions.to_h { |entry| [entry[:path], SeoIdSet.new] }
      groups = definitions.group_by { |entry| entry[:market] }
      SeoSnapshot.builder.public_rows.each do |row|
        location = [row[:area], row[:address], row[:nearest_station]].map(&:to_s)
        genres = row[:seo_genre_tokens] || ShopGenreFilter.tokens(row[:genre], row[:genre_other])
        station_text = row[:keyword_station_text] || ShopKeywordSearch.document([row[:nearest_station]])
        groups.each_value do |entries|
          next unless location.any? { |value| value.include?(entries.first[:market_label]) }
          entries.each do |entry|
            match = case entry[:type]
            when "genre" then (genres & entry[:terms]).any?
            when "smoking" then row[:approved] && !row[:on_hold] && row[:smoking_area] == Shop.smoking_areas.fetch(entry[:smoking])
            when "station" then ShopKeywordSearch.tokens(entry[:station]).all? { |token| station_text.include?(token) }
            else true
            end
            result.fetch(entry[:path]) << row[:id] if match
          end
        end
      end
      result.transform_values(&:seal)
    end
  end

  def decision(entry)
    count = snapshot.fetch(entry[:path]).size
    canonical = entry[:path]
    @index_policy ||= SeoIndexPolicy.new
    published = @index_policy.eligible?(entry[:path], count: count, ids: snapshot.fetch(entry[:path]))
    reason = @index_policy.reason(entry[:path], count: count, ids: snapshot.fetch(entry[:path]))
    if published && %w[genre smoking].include?(entry[:type])
      parent = snapshot.fetch("/#{entry[:market]}").size
      if parent - count < GeographicFacets::MIN_DIFFERENCE || count.fdiv(parent) > GeographicFacets::MAX_PARENT_SHARE
        published = false; canonical = "/#{entry[:market]}"; reason = "near_parent"
      end
    end
    { count: count, published: published, canonical: canonical, reason: reason }
  end

  def published = definitions.select { |entry| decision(entry)[:published] }

  def metadata(entry, count:)
    { heading: entry[:label], title: "#{entry[:label]}｜吸えログ",
      description: "#{entry[:label]}を#{count}件掲載。喫煙できる席・たばこの種類・曜日や時間、確認状況・営業時間・地図を比較できます。登録情報が未確認の店舗も含まれるため、来店前に詳細をご確認ください。" }
  end
end
