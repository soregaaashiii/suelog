# /Users/kawamuratakuya/dev/suelog/app/controllers/maps_controller.rb
# frozen_string_literal: true

class MapsController < ApplicationController
  def index
    base = params[:smoking_area].present? || params[:smoking_type].present? || params[:open_now_only] == "1" ? Shop.approved : Shop.public_listing
    scope = base.where.not(latitude: nil, longitude: nil)
    @shops = []
    unless request.format.json?
      @shops_count = scope.count
      @map_smoking_badges_payload = {}
      @map_shops_payload = []
      return
    end

    if params[:area_bounds] == "1" && params[:area_id].present?
      area = AreaNode.active.find(params[:area_id]).canonical
      area_scope = area.shop_scope(Shop.public_listing.where.not(latitude: nil, longitude: nil))
      south, west, north, east = area_scope.pick(Arel.sql("MIN(latitude)"), Arel.sql("MIN(longitude)"), Arel.sql("MAX(latitude)"), Arel.sql("MAX(longitude)"))
      return render json: { kind: area.kind, bounds: south ? { south: south, west: west, north: north, east: east } : nil }
    end

    begin
      south, west, north, east = %i[south west north east].map { |key| Float(params.require(key)) }
      raise ArgumentError unless [south, west, north, east].all?(&:finite?) && south.between?(-90, 90) && north.between?(-90, 90) && west.between?(-180, 180) && east.between?(-180, 180) && south < north && west < east
    rescue ArgumentError, TypeError, ActionController::ParameterMissing
      return render json: { error: "検索範囲を確認してください" }, status: :unprocessable_entity
    end
    scope = scope.where(latitude: south..north, longitude: west..east)
    if params[:genre_id].present?
      scope = GenreNode.active.find(params[:genre_id]).shop_scope(scope)
    elsif (legacy_alias = GenreAlias.legacy_match(params[:genre]))
      scope = scope.where(id: ShopGenreMembership.where(genre_node_id: legacy_alias.genre_node_id).select(:shop_id))
      @resolved_legacy_genre = true
    end
    scope = AreaNode.active.find(params[:area_id]).shop_scope(scope) if params[:area_id].present?
    if params[:radius].present?
      begin
        center_lat, center_lng = %i[center_lat center_lng].map { |key| Float(params.require(key)) }
        radius = Float(params[:radius])
        raise ArgumentError unless center_lat.finite? && center_lng.finite? && center_lat.abs < 85 && center_lng.abs <= 180 && radius.between?(1, 800)
      rescue ArgumentError, TypeError, ActionController::ParameterMissing
        return render json: { error: "初期検索範囲を確認してください" }, status: :unprocessable_entity
      end
      ids = scope.pluck(:id, :latitude, :longitude).filter_map do |id, lat, lng|
        rad = Math::PI / 180
        a = Math.sin((lat - center_lat) * rad / 2)**2 + Math.cos(lat * rad) * Math.cos(center_lat * rad) * Math.sin((lng - center_lng) * rad / 2)**2
        id if 6_371_000 * 2 * Math.asin(Math.sqrt([a, 1].min)) <= radius
      end
      scope = scope.where(id: ids)
    end
    scope = ShopKeywordSearch.apply(scope, params[:q]) if params[:q].present?
    scope = ShopKeywordSearch.apply(scope, params[:station], station: true) if params[:station].present?
    columns = Shop.column_names - %w[raw_import_text import_metadata note keyword_search_text keyword_station_text]
    @shops = scope.select(*columns).order(last_confirmed_on: :desc, id: :desc).to_a
    @open_now_cache = {}
    @opening_status = ShopOpeningStatus.new
    @shops.select! do |shop|
      (@resolved_legacy_genre || params[:genre_id].present? || params[:genre].blank? || genre_candidates_for(shop).include?(params[:genre]) || (params[:genre] == "その他" && shop.genre == "その他")) &&
        (params[:smoking_area].blank? || shop.smoking_area == params[:smoking_area]) &&
        (params[:smoking_type].blank? || shop.smoking_search_types.include?(params[:smoking_type])) &&
        (params[:open_now_only] != "1" || open_now_for(shop))
    end
    total = @shops.size
    partition = MapShopClusters.call(@shops, zoom: params[:zoom])
    individuals = partition.fetch(:shops)
    clusters = partition.fetch(:clusters)
    quick_shops = clusters.any? ? @shops.first(6) : []
    # Generate detailed data only for visible individual pins and the six action cards.
    @map_smoking_badges_payload = {}
    payload_by_id = (individuals + quick_shops).uniq(&:id).to_h do |shop|
      badge_key = (shop.advanced_smoking_schedules? || shop.smoking_seat_locations?) ? "schedule:#{shop.id}" : [ shop.smoking_area, shop.smoking_type ].join(":")
      @map_smoking_badges_payload[badge_key] ||= ((shop.advanced_smoking_schedules? || shop.smoking_seat_locations?) ? helpers.refine_shop_smoking_badges(shop) : helpers.refine_smoking_badges(shop.smoking_area, shop.smoking_type)).to_s
      [shop.id, {
        id: shop.id,
        name: shop.name.to_s,
        address: shop.address.to_s,
        nearest_station: shop.nearest_station.to_s,
        genre: shop.try(:genre).to_s,
        genre_label: genre_label_for(shop),
        genre_tokens: genre_candidates_for(shop),

        smoking_area: shop.try(:smoking_area).to_s,
        smoking_area_label: smoking_area_label_for(shop),
        smoking_type: shop.try(:smoking_type).to_s,
        smoking_type_label: shop.advanced_smoking_schedules? ? "条件ごとの時間をご確認ください" : smoking_type_label_for(shop),
        smoking_badge_key: badge_key,
        open_now: open_now_for(shop),
        open_now_label: open_now_for(shop) ? "営業中" : "営業時間外",
        lat: shop.latitude.to_f,
        lng: shop.longitude.to_f,
        url: shop_path(shop),
        phone_label: shop.phone.to_s,
        phone_url: phone_track_url_for(shop),
        map_url: map_track_url_for(shop),
        booking_label: booking_label_for(shop),
        booking_url: booking_track_url_for(shop)
      }]
    end
    @map_shops_payload = individuals.map { |shop| payload_by_id.fetch(shop.id) }
    render json: { shops: @map_shops_payload, quick_shops: clusters.any? ? quick_shops.map { |shop| payload_by_id.fetch(shop.id) } : nil,
      badges: @map_smoking_badges_payload, clusters: clusters, total: total }
  end

  private

  def phone_track_url_for(shop)
    digits = shop.phone.to_s.gsub(/[^0-9]/, "")
    return if digits.blank?

    track_click_shop_path(shop, kind: "phone_click", target_url: "tel:#{digits}")
  end

  def map_track_url_for(shop)
    query = [ shop.name, shop.address ].compact.join(" ")
    target_url =
      if shop.latitude.present? && shop.longitude.present?
        "https://www.google.com/maps/dir/?api=1&destination=#{ERB::Util.url_encode("#{shop.latitude},#{shop.longitude}")}"
      else
        "https://www.google.com/maps/search/?api=1&query=#{ERB::Util.url_encode(query)}"
      end

    track_click_shop_path(shop, kind: "map_click", target_url: target_url)
  end

  def booking_provider_for(shop)
    @booking_provider_cache ||= {}
    @booking_provider_cache.fetch(shop.id) do
      hidden = (@hidden_booking_providers ||= BookingProviderSetting.hidden_providers)
      @booking_provider_cache[shop.id] = AffiliateClicks::Destination::PROVIDERS.find do |provider|
        AffiliateClicks::Destination.booking_url(shop, provider, hidden_providers: hidden).present?
      end
    end
  end

  def booking_track_url_for(shop)
    provider = booking_provider_for(shop)
    return unless provider
    affiliate_click_path(token: AffiliateClicks::Destination.token(source: "shop", id: shop.id, provider: provider, page: "/map", placement: "map_popup"))
  end

  def booking_target_url_for(shop)
    provider = booking_provider_for(shop)
    AffiliateClicks::Destination.booking_url(shop, provider) if provider
  end

  def booking_label_for(shop)
    provider = booking_provider_for(shop)
    return shop.custom_affiliate_label.presence || "空席を確認" if provider == "custom"
    { "hotpepper" => "ホットペッパーで見る", "tabelog" => "食べログで見る", "gurunavi" => "ぐるなびで見る" }[provider]
  end

  def genre_label_for(shop)
    if shop.respond_to?(:display_genre)
      shop.display_genre.to_s
    elsif shop.respond_to?(:genre)
      shop.genre.to_s
    else
      ""
    end
  end

  def smoking_area_label_for(shop)
    if shop.respond_to?(:smoking_area_i18n)
      shop.smoking_area_i18n.to_s
    elsif shop.respond_to?(:smoking_area_label)
      shop.smoking_area_label.to_s
    else
      ""
    end
  end

  def smoking_type_label_for(shop)
    if shop.respond_to?(:smoking_type_i18n)
      shop.smoking_type_i18n.to_s
    elsif shop.respond_to?(:smoking_type_label)
      shop.smoking_type_label.to_s
    else
      ""
    end
  end

  def open_now_for(shop)
    return false unless shop.respond_to?(:open_now?)

    @open_now_cache.fetch(shop.id) { @open_now_cache[shop.id] = !!(@opening_status ||= ShopOpeningStatus.new).for_shop(shop) }
  rescue StandardError
    false
  end

  def genre_candidates_for(shop)
    values = []

    base_genre = shop.try(:genre).to_s.strip
    values << base_genre if base_genre.present? && base_genre != "その他"

    if base_genre == "その他"
      other = shop.try(:genre_other).to_s
      values.concat(Shop.split_genre_text(other))
    end

    if values.blank?
      label = genre_label_for(shop)
      values.concat(Shop.split_genre_text(label))
    end

    values
      .map { |v| v.to_s.strip }
      .reject(&:blank?)
      .uniq
  end
end
