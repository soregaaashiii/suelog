# /Users/kawamuratakuya/dev/suelog/app/controllers/home_controller.rb
# frozen_string_literal: true

class HomeController < ApplicationController
  AREA_GENRE_MAP = {
    "izakaya" => { label: "居酒屋", terms: [ "居酒屋" ] },
    "bar" => { label: "バー・パブ", terms: [ "バー", "パブ", "ハブ", "ラウンジ" ] },
    "cafe" => { label: "カフェ", terms: [ "カフェ", "喫茶店" ] },
    "yakiniku" => { label: "焼肉", terms: [ "焼肉" ] },
    "yakitori" => { label: "焼鳥", terms: [ "焼鳥" ] },
    "seafood" => { label: "海鮮", terms: [ "海鮮" ] },
    "sushi" => { label: "寿司", terms: [ "寿司" ] },
    "kushikatsu" => { label: "串カツ", terms: [ "串カツ" ] },
    "teppanyaki" => { label: "鉄板焼き", terms: [ "鉄板焼き" ] },
    "okonomiyaki" => { label: "お好み焼き", terms: [ "お好み焼き" ] },
    "ramen" => { label: "ラーメン", terms: [ "ラーメン" ] },
    "chinese" => { label: "中華", terms: [ "中華" ] },
    "korean" => { label: "韓国料理", terms: [ "韓国料理" ] },
    "italian" => { label: "イタリアン", terms: [ "イタリアン" ] },
    "french" => { label: "フレンチ", terms: [ "フレンチ" ] },
    "spanish" => { label: "スパニッシュ", terms: [ "スパニッシュ" ] },
    "dining-bar" => { label: "ダイニングバー", terms: [ "ダイニングバー" ] },
    "bal" => { label: "バル", terms: [ "バル" ] },
    "bistro" => { label: "ビストロ", terms: [ "ビストロ" ] },
    "wine-bar" => { label: "ワインバー", terms: [ "ワインバー" ] },
    "sports-bar" => { label: "スポーツバー", terms: [ "スポーツバー" ] },
    "oyster-bar" => { label: "オイスターバー", terms: [ "オイスターバー" ] },
    "steak" => { label: "ステーキ", terms: [ "ステーキ" ] },
    "gyoza" => { label: "餃子", terms: [ "餃子" ] },
    "motsunabe" => { label: "もつ鍋", terms: [ "もつ鍋" ] },
    "creative" => { label: "創作料理", terms: [ "創作料理" ] },
    "washoku" => { label: "和食", terms: [ "和食" ] },
    "shisha" => { label: "シーシャ", terms: [ "シーシャ" ] },
    "snack" => { label: "スナック", terms: [ "スナック" ] },
    "lounge" => { label: "ラウンジ", terms: [ "ラウンジ" ] },
    "tachinomi" => { label: "立ち飲み", terms: [ "立ち飲み" ] }
  }.freeze

  STATION_SLUG_MAP = {
    "umeda" => {
      "osaka" => "大阪駅",
      "umeda" => "梅田駅",
      "higashi-umeda" => "東梅田駅",
      "nishi-umeda" => "西梅田駅",
      "kitashinchi" => "北新地駅",
      "nakazakicho" => "中崎町駅",
      "nakatsu" => "中津駅",
      "fukushima" => "福島駅"
    },
    "namba" => {
      "namba" => "なんば駅",
      "nanba" => "難波駅",
      "jr-namba" => "JR難波駅",
      "osaka-namba" => "大阪難波駅",
      "shinsaibashi" => "心斎橋駅",
      "nipponbashi" => "日本橋駅",
      "daikokucho" => "大国町駅",
      "sakuragawa" => "桜川駅"
    }
  }.freeze

  SORT_OPTIONS = %w[recommended rating reviews_count newest].freeze
  FULLWIDTH_SPACE = "\u3000"
  ListingRankedShop = Struct.new(:attributes) do
    def id = attributes.fetch("id")
    def [](key)
      key = key.to_s
      if key == "created_at_sort" && !attributes.key?(key)
        # The SQL text preserves the database timezone/format of the legacy key.
        # Only actual boundary candidates need this suffix in recommended order.
        attributes[key] = attributes["created_at_rank_text"].to_s[0, 19].delete("- :").to_i
      end
      attributes[key]
    end
  end

  def index
  track_page_view

  set_default_page_meta!
  validate_seo_route!
  return if redirect_legacy_alias!
  if request.path_parameters[:station].present? && !STATION_SLUG_MAP.values.any? { |stations| stations.key?(current_station_slug.to_s) }
    raise ActionController::RoutingError, "Not Found"
  end
  if request.path_parameters[:genre].present? && current_area_genre_config.blank?
    raise ActionController::RoutingError, "Not Found"
  end
  return if redirect_to_canonical_station_path!
  apply_area_page_context_from_params!

  build_listing!
  render :index
end

  def umeda
    track_page_view

    set_default_page_meta!
    apply_umeda_context!

    build_listing!
    render :index
  end

  def umeda_genre
    track_page_view

    set_default_page_meta!
    apply_umeda_genre_context!

    build_listing!
    render :index
  end

  def namba
    track_page_view

    set_default_page_meta!
    apply_namba_context!

    build_listing!
    render :index
  end

  def namba_genre
    track_page_view

    set_default_page_meta!
    apply_namba_genre_context!

    build_listing!
    render :index
  end

  private

def set_default_page_meta!
  @recommended_articles = Article.none
  @search_form_url = root_path
  @clear_filters_url = root_path
  @page_title = "吸えログ in大阪｜大阪で喫煙できる飲食店を探せる"
  @page_description = "大阪で喫煙できる飲食店を探せる吸えログ。席で喫煙可・喫煙所あり・加熱式のみなどの情報を掲載しています。"
  @page_heading = "ヒットした店舗"
  @page_subtitle = "大阪の喫煙可能店舗を一覧で確認できます"
  @area_intro_title = nil
  @area_intro_text = nil
  @canonical_url = root_url
  @is_area_page = false
  @area_nav_links = []
  @forced_area_keyword = nil
  @forced_area_label = nil
  @forced_genre = nil
  @forced_genre_slug = nil
  @forced_genre_label = nil
  @forced_genre_terms = []
  @forced_station_keyword = nil
  @forced_station_label = nil
  @current_area_key = current_area_key
  @pagination_params = {}
  @pagination_base_path = root_path
end

def redirect_to_canonical_station_path!
  return false unless station_route_request?

  actual_area =
    if request.path.start_with?("/namba")
      "namba"
    elsif request.path.start_with?("/umeda")
      "umeda"
    else
      request.path_parameters[:area].to_s
    end

  canonical_area = station_area_override
  return false if canonical_area.blank?
  return false if canonical_area == actual_area

  target_path =
    case canonical_area
    when "namba"
      namba_station_path(current_station_slug)
    when "umeda"
      umeda_station_path(current_station_slug)
    end

  return false if target_path.blank?

  query = request.query_parameters.to_h.to_query
  target_url = query.present? ? "#{target_path}?#{query}" : target_path

  redirect_to target_url, status: :moved_permanently
  true
end

  def validate_seo_route!
    if params[:area].present? && !%w[umeda namba].include?(params[:area].to_s)
      raise ActionController::RoutingError, "Not Found"
    end
    smoking = request.path_parameters[:smoking_area]
    if smoking.present? && !%w[all_smoking separated smoking_allowed].include?(smoking)
      raise ActionController::RoutingError, "Not Found"
    end
  end

  def redirect_legacy_alias!
    target = if request.path_parameters[:smoking_area] == "smoking_allowed"
      "/#{current_area_key}/smoking/all_smoking"
    elsif request.path.match?(%r{\A/(umeda|namba)/(genre|smoking)/?\z})
      "/#{current_area_key}"
    end
    return false unless target
    query = request.query_parameters.to_query
    redirect_to(query.present? ? "#{target}?#{query}" : target, status: :moved_permanently)
    true
  end

  def current_area_key
  override = station_area_override
  return override if override.present?

  return "namba" if request.path.start_with?("/namba")
  return "umeda" if request.path.start_with?("/umeda")

  request.path_parameters[:area].presence || params[:area].presence
end

  def station_area_override
    return nil unless station_route_request?

    slug = current_station_slug.to_s
    return nil if slug.blank?

    matched_areas = STATION_SLUG_MAP.select { |_area, stations| stations.key?(slug) }.keys
    return matched_areas.first if matched_areas.one?

    nil
  end

  def apply_area_page_context_from_params!
    case current_area_key.to_s
    when "umeda"
      if station_route_request?
        apply_umeda_station_context!
      elsif genre_route_request?
        apply_umeda_genre_context!
      else
        apply_umeda_context!
      end
    when "namba"
      if station_route_request?
        apply_namba_station_context!
      elsif genre_route_request?
        apply_namba_genre_context!
      else
        apply_namba_context!
      end
    end
  end

  def apply_umeda_context!
    @forced_area_keyword = "梅田"
    @forced_area_label = "梅田"
    @forced_genre = nil
    @forced_genre_slug = nil
    @forced_genre_label = nil
    @forced_genre_terms = []
    @forced_station_keyword = nil
    @forced_station_label = nil
    @is_area_page = true
    @search_form_url = umeda_path
    @clear_filters_url = umeda_path
    @area_nav_links = umeda_nav_links
    @current_area_key = "umeda"

    smoking_area = normalized_smoking_area_param

    case smoking_area
    when "all_smoking"
      @page_title = "梅田で席で吸える店まとめ｜席で喫煙可の飲食店一覧【吸えログ】"
      @page_description = "梅田で席で喫煙可の飲食店を掲載。席でそのまま吸える店を探したい人向けに、喫煙タイプ・最寄駅・営業時間をまとめています。"
      @page_heading = "梅田で席で吸える店"
      @page_subtitle = "梅田エリアで席で喫煙可の店舗を一覧で確認できます"
      @area_intro_title = "梅田で席で吸える店を探す"
      @area_intro_text = "梅田で席で吸える飲食店をまとめています。移動せずにその場で吸いたい人、飲み会や仕事帰りに使いやすい店を探したい人向けの一覧です。"
      @canonical_url = umeda_smoking_url("all_smoking")
      @clear_filters_url = umeda_smoking_path("all_smoking")
    when "separated"
      @page_title = "梅田で喫煙所ありの店まとめ｜喫煙可の飲食店一覧【吸えログ】"
      @page_description = "梅田で喫煙所ありの飲食店を掲載。完全禁煙は困るけれど、喫煙場所が分かれている店を探したい人向けに最寄駅や営業時間も確認できます。"
      @page_heading = "梅田で喫煙所ありの店"
      @page_subtitle = "梅田エリアで喫煙所ありの店舗を一覧で確認できます"
      @area_intro_title = "梅田で喫煙所ありの店を探す"
      @area_intro_text = "梅田で喫煙所ありの飲食店をまとめています。吸える場所が明確な店を探したい人向けに、使いやすい喫煙可能店を一覧で見られます。"
      @canonical_url = umeda_smoking_url("separated")
      @clear_filters_url = umeda_smoking_path("separated")
    else
      @page_title = "梅田で喫煙可の店まとめ｜席で吸える・喫煙所あり【吸えログ】"
      @page_description = "梅田で喫煙できる飲食店を掲載。席で喫煙可・喫煙所あり・加熱式のみ対応など、梅田の喫煙可能店をまとめて探せます。"
      @page_heading = "梅田で喫煙できる店"
      @page_subtitle = "梅田エリアの喫煙可能店舗を一覧で確認できます"
      @area_intro_title = "梅田で喫煙可の店を探す"
      @area_intro_text = "梅田で喫煙できる飲食店をまとめています。席で吸える店、喫煙所ありの店、加熱式のみ対応の店などをまとめて探したい人向けの入口ページです。"
      @canonical_url = umeda_url
      @clear_filters_url = umeda_path
    end
  end

  def apply_umeda_genre_context!
    genre_config = current_area_genre_config
    raise ActionController::RoutingError, "Not Found" if genre_config.blank?

    genre_label = genre_config[:label]

    @forced_area_keyword = "梅田"
    @forced_area_label = "梅田"
    @forced_genre = genre_label
    @forced_genre_slug = current_genre_slug
    @forced_genre_label = genre_label
    @forced_genre_terms = Array(genre_config[:terms])
    @forced_station_keyword = nil
    @forced_station_label = nil
    @is_area_page = true
    @search_form_url = umeda_genre_path(current_genre_slug)
    @clear_filters_url = umeda_genre_path(current_genre_slug)
    @area_nav_links = umeda_nav_links
    @current_area_key = "umeda"

    @page_title = "梅田で喫煙できる#{genre_label}まとめ｜喫煙可の店一覧【吸えログ】"
    @page_description = "梅田で喫煙できる#{genre_label}を掲載。喫煙エリア、喫煙タイプ、最寄駅、営業時間を確認しながら使いやすい店を探せます。"
    @page_heading = "梅田で喫煙できる#{genre_label}"
    @page_subtitle = "梅田エリアの喫煙可能な#{genre_label}を一覧で確認できます"
    @area_intro_title = "梅田で喫煙できる#{genre_label}を探す"
    @area_intro_text = "梅田で喫煙できる#{genre_label}をまとめています。飲み会、仕事帰り、1人利用などに合わせて喫煙可能店を探しやすい一覧ページです。"
    @canonical_url = umeda_genre_url(current_genre_slug)
  end

  def apply_umeda_station_context!
    station_label = current_station_label
    raise ActionController::RoutingError, "Not Found" if station_label.blank?

    @forced_area_keyword = "梅田"
    @forced_area_label = "梅田"
    @forced_genre = nil
    @forced_genre_slug = nil
    @forced_genre_label = nil
    @forced_genre_terms = []
    @forced_station_keyword = station_label
    @forced_station_label = station_label
    @is_area_page = true
    @search_form_url = umeda_station_path(current_station_slug)
    @clear_filters_url = umeda_station_path(current_station_slug)
    @area_nav_links = umeda_nav_links + umeda_station_nav_links
    @current_area_key = "umeda"

    @page_title = "#{station_label}周辺で喫煙できる店｜席で吸える・喫煙所あり【吸えログ】"
    @page_description = "#{station_label}周辺で喫煙できる飲食店を掲載。#{station_label}近くで席で喫煙可の店、喫煙所ありの店、加熱式のみ対応の店などを探せます。"
    @page_heading = "#{station_label}周辺で喫煙できる店"
    @page_subtitle = "#{station_label}近くの喫煙可能店舗を一覧で確認できます"
    @area_intro_title = "#{station_label}周辺で喫煙できる店を探す"
    @area_intro_text = "#{station_label}近くで喫煙できる店をまとめています。吸える居酒屋、バー、カフェなどを探したい人向けに、席で喫煙可・喫煙所あり・加熱式のみ対応の店を一覧で見られます。仕事帰りや待ち合わせ前後に入りやすい、#{station_label}周辺の喫煙可能店を探したいときの入口ページとして使えます。"
    @canonical_url = umeda_station_url(current_station_slug)
  end

  def apply_namba_context!
    @forced_area_keyword = "難波"
    @forced_area_label = "難波"
    @forced_genre = nil
    @forced_genre_slug = nil
    @forced_genre_label = nil
    @forced_genre_terms = []
    @forced_station_keyword = nil
    @forced_station_label = nil
    @is_area_page = true
    @search_form_url = namba_path
    @clear_filters_url = namba_path
    @area_nav_links = namba_nav_links
    @current_area_key = "namba"

    smoking_area = normalized_smoking_area_param

    case smoking_area
    when "all_smoking"
      @page_title = "難波で席で吸える店まとめ｜席で喫煙可の飲食店一覧【吸えログ】"
      @page_description = "難波で席で喫煙可の飲食店を掲載。席でそのまま吸える店を探したい人向けに、喫煙タイプ・最寄駅・営業時間をまとめています。"
      @page_heading = "難波で席で吸える店"
      @page_subtitle = "難波エリアで席で喫煙可の店舗を一覧で確認できます"
      @area_intro_title = "難波で席で吸える店を探す"
      @area_intro_text = "難波で席で吸える飲食店をまとめています。移動せずその場で吸いたい人や、二軒目・待ち合わせ前に使いやすい店を探したい人向けです。"
      @canonical_url = namba_smoking_url("all_smoking")
      @clear_filters_url = namba_smoking_path("all_smoking")
    when "separated"
      @page_title = "難波で喫煙所ありの店まとめ｜喫煙可の飲食店一覧【吸えログ】"
      @page_description = "難波で喫煙所ありの飲食店を掲載。完全禁煙は困るけれど、喫煙場所が分かれている店を探したい人向けに最寄駅や営業時間も確認できます。"
      @page_heading = "難波で喫煙所ありの店"
      @page_subtitle = "難波エリアで喫煙所ありの店舗を一覧で確認できます"
      @area_intro_title = "難波で喫煙所ありの店を探す"
      @area_intro_text = "難波で喫煙所ありの飲食店をまとめています。喫煙場所が明確な店を探したい人向けに、使いやすい喫煙可能店を一覧で見られます。"
      @canonical_url = namba_smoking_url("separated")
      @clear_filters_url = namba_smoking_path("separated")
    else
      @page_title = "難波で喫煙可の店まとめ｜席で吸える・喫煙所あり【吸えログ】"
      @page_description = "難波で喫煙できる飲食店を掲載。席で喫煙可・喫煙所あり・加熱式のみ対応など、難波の喫煙可能店をまとめて探せます。"
      @page_heading = "難波で喫煙できる店"
      @page_subtitle = "難波エリアの喫煙可能店舗を一覧で確認できます"
      @area_intro_title = "難波で喫煙可の店を探す"
      @area_intro_text = "難波で喫煙できる飲食店をまとめています。席で吸える店、喫煙所ありの店、加熱式のみ対応の店などをまとめて探したい人向けの入口ページです。"
      @canonical_url = namba_url
      @clear_filters_url = namba_path
    end
  end

  def apply_namba_genre_context!
    genre_config = current_area_genre_config
    raise ActionController::RoutingError, "Not Found" if genre_config.blank?

    genre_label = genre_config[:label]

    @forced_area_keyword = "難波"
    @forced_area_label = "難波"
    @forced_genre = genre_label
    @forced_genre_slug = current_genre_slug
    @forced_genre_label = genre_label
    @forced_genre_terms = Array(genre_config[:terms])
    @forced_station_keyword = nil
    @forced_station_label = nil
    @is_area_page = true
    @search_form_url = namba_genre_path(current_genre_slug)
    @clear_filters_url = namba_genre_path(current_genre_slug)
    @area_nav_links = namba_nav_links
    @current_area_key = "namba"

    @page_title = "難波で喫煙できる#{genre_label}まとめ｜喫煙可の店一覧【吸えログ】"
    @page_description = "難波で喫煙できる#{genre_label}を掲載。喫煙エリア、喫煙タイプ、最寄駅、営業時間を確認しながら使いやすい店を探せます。"
    @page_heading = "難波で喫煙できる#{genre_label}"
    @page_subtitle = "難波エリアの喫煙可能な#{genre_label}を一覧で確認できます"
    @area_intro_title = "難波で喫煙できる#{genre_label}を探す"
    @area_intro_text = "難波で喫煙できる#{genre_label}をまとめています。飲み会、二軒目、休憩などに合わせて喫煙可能店を探しやすい一覧ページです。"
    @canonical_url = namba_genre_url(current_genre_slug)
  end

  def apply_namba_station_context!
    station_label = current_station_label
    raise ActionController::RoutingError, "Not Found" if station_label.blank?

    @forced_area_keyword = "難波"
    @forced_area_label = "難波"
    @forced_genre = nil
    @forced_genre_slug = nil
    @forced_genre_label = nil
    @forced_genre_terms = []
    @forced_station_keyword = station_label
    @forced_station_label = station_label
    @is_area_page = true
    @search_form_url = namba_station_path(current_station_slug)
    @clear_filters_url = namba_station_path(current_station_slug)
    @area_nav_links = namba_nav_links + namba_station_nav_links
    @current_area_key = "namba"

    @page_title = "#{station_label}周辺で喫煙できる店｜席で吸える・喫煙所あり【吸えログ】"
    @page_description = "#{station_label}周辺で喫煙できる飲食店を掲載。#{station_label}近くで席で喫煙可の店、喫煙所ありの店、加熱式のみ対応の店などを探せます。"
    @page_heading = "#{station_label}周辺で喫煙できる店"
    @page_subtitle = "#{station_label}近くの喫煙可能店舗を一覧で確認できます"
    @area_intro_title = "#{station_label}周辺で喫煙できる店を探す"
    @area_intro_text = "#{station_label}近くで喫煙できる店をまとめています。吸える居酒屋、バー、カフェなどを探したい人向けに、席で喫煙可・喫煙所あり・加熱式のみ対応の店を一覧で見られます。移動前後や待ち合わせの合間に入りやすい、#{station_label}周辺の喫煙可能店を探したいときの入口ページとして使えます。"
    @canonical_url = namba_station_url(current_station_slug)
  end

  def current_genre_slug
    route_genre_slug.presence
  end

  def route_genre_slug
    request.path_parameters[:genre].to_s.presence
  end

  def current_area_genre_config
    AREA_GENRE_MAP[route_genre_slug.to_s]
  end

  def station_route_request?
    request.path_parameters[:station].present?
  end

  def genre_route_request?
    route_genre_slug.present? && request.query_parameters["genre"].blank?
  end

  def current_station_slug
    request.path_parameters[:station].to_s.presence
  end

  def current_station_label
    area_key = @current_area_key.presence || current_area_key.to_s
    slug = current_station_slug.to_s
    mapped = STATION_SLUG_MAP.dig(area_key, slug)
    return mapped if mapped.present?

    fallback_mapped = STATION_SLUG_MAP.values.map { |stations| stations[slug] }.compact.first
    return fallback_mapped if fallback_mapped.present?
    return nil if slug.blank?

    slug.tr("-", " ").strip
  end

  def build_listing!
  set_recommended_articles!
  @per = params[:per].to_i
  @per = 30 unless [ 30, 50, 100 ].include?(@per)

  @current_sort = normalized_sort_param
  @open_now_only = open_now_only_param?
  @listing_query = cleaned_listing_query
  @pagination_params = pagination_params_for_links
  @pagination_base_path = pagination_base_path

  genre_terms = effective_genre_terms
  station_q = effective_station_query
  smoking_area = normalized_smoking_area_param
  smoking_type = params[:smoking_type].to_s.strip
  keyword_q = normalized_keyword_query(params[:q])

  geographic_approval = @geographic_scope&.where_values_hash
  approved_geography = SeoSnapshot.strict? && @current_sort == "recommended" &&
    geographic_approval&.fetch("approved", nil) == true && geographic_approval&.fetch("on_hold", nil) == false
  base = (smoking_area.present? || smoking_type.present? || @open_now_only || approved_geography) ? Shop.approved : Shop.public_listing

  base = base.merge(@geographic_scope) if @geographic_scope
  if params[:area_id].present?
    @selected_search_area = AreaNode.active.find(params[:area_id])
    base = @selected_search_area.shop_scope(base)
  end

  if @forced_area_keyword.present?
    like = "%#{@forced_area_keyword}%"
    area_sql = <<~SQL.squish
      shops.area LIKE :like
      OR shops.address LIKE :like
      OR shops.nearest_station LIKE :like
    SQL
    base = base.where(area_sql, like: like)
  end

  if params[:genre_id].present?
    @selected_search_genre = GenreNode.active.find(params[:genre_id])
    base = @selected_search_genre.shop_scope(base)
  else
    legacy_alias = GenreAlias.legacy_match(params[:genre]) unless AREA_GENRE_MAP.key?(params[:genre])
    base = if legacy_alias
      base.where(id: ShopGenreMembership.where(genre_node_id: legacy_alias.genre_node_id).select(:shop_id))
    else
      ShopGenreFilter.apply(base, genre_terms)
    end
  end

  if station_q.present?
    base = ShopKeywordSearch.apply(base, station_q, station: true)
  end

  if smoking_area.present?
    smoking_area_value = Shop.smoking_areas[smoking_area]
    base = base.where(shops: { smoking_area: smoking_area_value }) if smoking_area_value.present?
  end

  if smoking_type.present?
    smoking_type_value = Shop.smoking_types[smoking_type]
    if smoking_type_value.present?
      advanced = "CAST(shops.smoking_condition_schedules AS TEXT) NOT IN ('{}', 'null')"
      sql = "shops.smoking_type = :kind OR (#{advanced} AND shops.smoking_type_2 = :kind)"
      if smoking_type == "both_ok"
        sql += " OR (#{advanced} AND ((shops.smoking_type = 1 AND shops.smoking_type_2 = 2) OR (shops.smoking_type = 2 AND shops.smoking_type_2 = 1)))"
      end
      base = base.where(sql, kind: smoking_type_value)
    end
  end

  if keyword_q.present?
    keyword_tokens = ShopKeywordSearch.tokens(keyword_q)
    keyword_tokens.each do |token|
      base = ShopKeywordSearch.apply_token(base, token)
    end
  end

  if params[:needs_review].present?
    cutoff = 2.years.ago.to_date
    base = base.where("shops.last_confirmed_on IS NULL OR shops.last_confirmed_on < ?", cutoff)
  end

  if SeoSnapshot.strict?
    ranking_scope = base.select(
      "shops.id", "CASE WHEN shops.on_hold THEN 1 ELSE 0 END AS non_smoking_priority",
      "shops.last_confirmed_on",
      *(@open_now_only ? ShopOpeningStatus::COLUMNS.map { |column| "shops.#{column}" } : []),
      "COALESCE(CAST(REPLACE(CAST(shops.last_confirmed_on AS VARCHAR), '-', '') AS INTEGER), 0) AS confirmed_on_sort",
      "CAST(shops.created_at AS VARCHAR) AS created_at_rank_text"
    )
    review_statistics = PublicListingSignals.snapshot.fetch("reviews")
    result = Shop.connection.select_all(listing_ranking_sql(base, ranking_scope))
    columns = result.columns.each_with_index.to_h.freeze
    records = result.rows.map do |values|
      ListingScalarRow.new(values, columns, review_statistics)
    end
  else
    ranking_scope = base
      .left_joins(:reviews)
      .select(
        "shops.id",
        "CASE WHEN shops.on_hold THEN 1 ELSE 0 END AS non_smoking_priority",
        "shops.last_confirmed_on",
        "shops.opening_hours_json",
        "shops.opening_hours_text",
        "shops.holiday_hours_text",
        "COALESCE(CAST(REPLACE(CAST(shops.last_confirmed_on AS VARCHAR), '-', '') AS INTEGER), 0) AS confirmed_on_sort",
        "COALESCE(CAST(REPLACE(REPLACE(REPLACE(SUBSTR(CAST(shops.created_at AS VARCHAR), 1, 19), '-', ''), ' ', ''), ':', '') AS BIGINT), 0) AS created_at_sort",
        "COALESCE(AVG(CASE WHEN reviews.approved THEN reviews.rating END), 0) AS avg_rating",
        "COALESCE(SUM(CASE WHEN reviews.approved THEN 1 ELSE 0 END), 0) AS reviews_count",
        "COALESCE(SUM(CASE WHEN reviews.approved AND reviews.rating >= 4 THEN 1 ELSE 0 END), 0) AS high_rating_count",
        "COALESCE(SUM(CASE WHEN reviews.approved AND TRIM(COALESCE(reviews.comment, '')) <> '' THEN 1 ELSE 0 END), 0) AS comment_count",
        "MAX(CASE WHEN reviews.approved THEN reviews.created_at END) AS latest_review_at"
      )
      .group("shops.id")

    records = Shop.connection.select_all(ranking_scope.to_sql).map { |row| ListingRankedShop.new(row) }
  end
  opening_status = ShopOpeningStatus.new
  open_now_map = {}
  if @open_now_only
    records.select! do |shop|
      open_now_map[shop.id] = opening_status.for_row(shop.attributes)
    end
  end
  recommendation = ShopRecommendationScore.new(base.select(:id)) if @current_sort == "recommended" && records.any?
  @total_shops_count = SeoSnapshot.strict? ? PublicListingSignals.snapshot.fetch("total") : Shop.public_listing.count
  @shops_count = records.size
  if @is_area_page && (legacy_entry = LegacySeoPages.new.definition(request.path))
    legacy = LegacySeoPages.new
    generated = legacy.metadata(legacy_entry, count: @shops_count)
    @page_heading = generated[:heading]
    effective = SeoPageSetting.find_by(path: request.path)&.effective(generated) || generated
    @page_title, @page_description = effective.values_at(:title, :description)
    decision = legacy.decision(legacy_entry)
    @seo_publication_ids = legacy.snapshot.fetch(legacy_entry[:path])
    @seo_noindex ||= !decision[:published]
    @canonical_url = request.base_url + decision[:canonical]
  end

  if params[:page].present? && !params[:page].to_s.match?(/\A[1-9][0-9]*\z/)
    raise ActionController::RoutingError, "Not Found"
  end
  requested_page = params[:page].presence&.to_i || 1
  total_pages = (@shops_count.to_f / @per).ceil
  raise ActionController::RoutingError, "Not Found" if requested_page > [total_pages, 1].max
  if @is_area_page
    @seo_noindex ||= !SeoIndexPolicy.new.eligible?(request.path, count: @shops_count, ids: @seo_publication_ids || [])
    meaningful_query = request.query_parameters.except(*PublicSeoHelper::SEO_TRACKING_PARAMS).values.any?(&:present?)
    raise ActionController::RoutingError, "Not Found" if @shops_count.zero? && !meaningful_query
  end
  offset = (requested_page - 1) * @per
  skipped_ranked_rows = 0
  prefetched_page_records = nil
  unless @open_now_only
    records, skipped_ranked_rows = ShopListingOrder.new(@current_sort, recommendation: recommendation).window_candidates(records, offset: offset, per: @per)
    if SeoSnapshot.strict?
      # Fetch the bulky schedules only after the exact ranking boundary is
      # known. Keep every tie and every schedule when the selected sort needs it.
      if records.size <= @per * 2
        # A small candidate set can supply both the current schedules and the
        # final cards in one read. Large tie groups retain the narrow projection.
        prefetched_page_records = Shop.where(id: records.map(&:id))
          .select(*Shop.public_display_columns, *listing_statistics_projection(records)).index_by(&:id)
        records.each do |shop|
          schedule = prefetched_page_records[shop.id]&.attributes&.slice(*ShopOpeningStatus::COLUMNS) || {}
          open_now_map[shop.id] = opening_status.for_row(schedule)
        end
      else
        narrow_schedule_ids = records.size <= 500 || (records.size <= 10_000 && records.size < @shops_count * 0.75)
        schedule_scope = narrow_schedule_ids ? Shop.where(id: records.map(&:id)) : base
        columns = ["id", *ShopOpeningStatus::COLUMNS]
        schedules = schedule_scope.pluck(*columns).to_h { |values| [values.first, columns.zip(values).to_h] }
        records.each { |shop| open_now_map[shop.id] = opening_status.for_row(schedules.fetch(shop.id, {})) }
      end
    else
      records.each { |shop| open_now_map[shop.id] = opening_status.for_row(shop.attributes) }
    end
  end
  local_offset = offset - skipped_ranked_rows
  ranked = sort_shop_records(records, @current_sort, open_now_map, recommendation: recommendation, limit: local_offset + @per)
  page_items = ranked.slice(local_offset, @per) || []
  paginated = Kaminari.paginate_array(page_items, total_count: @shops_count, limit: @per, offset: offset)

  page_ids = paginated.map(&:id)
  # Review aggregates already belong to the ranking rows. Keep the same aliases
  # without joining and aggregating the reviews a second time for display.
  page_records = if prefetched_page_records
    prefetched_page_records.slice(*page_ids)
  else
    Shop.where(id: page_ids).select(*Shop.public_display_columns, *listing_statistics_projection(page_items)).index_by(&:id)
  end
  PublicPhotoPreloader.call(page_records.values)

  @open_now_map = open_now_map.slice(*page_ids)
  @shops = paginated.replace(page_ids.filter_map { |id| page_records[id] })
end

  def listing_ranking_sql(base, projection)
    # The two public states are disjoint. Reading them independently lets the
    # broad recommended listing use its covering index, while retaining the
    # exact latest-report rules for the small confirmed-non-smoking set.
    # Other sort modes keep their existing input order for equal-key rows.
    if @current_sort == "recommended" && base.to_sql == Shop.public_listing.to_sql
      columns = projection.select_values
      "#{Shop.approved.select(*columns).to_sql} UNION ALL #{Shop.confirmed_non_smoking.select(*columns).to_sql}"
    else
      projection.to_sql
    end
  end

  def listing_statistics_projection(items)
    %w[avg_rating reviews_count latest_review_at].map do |column|
      cases = items.map { |item| "WHEN #{item.id.to_i} THEN #{Shop.connection.quote(item[column])}" }.join(" ")
      cases.present? ? "CASE shops.id #{cases} END AS #{column}" : "NULL AS #{column}"
    end
  end

  def set_recommended_articles!
    return unless @is_area_page
    return if @current_area_key.blank?

    @recommended_articles =
      Article
        .published
        .recommended_for(@current_area_key)
        .with_attached_eyecatch
        .limit(3)
  end

  def effective_genre_param
    return normalized_genre_param(params[:genre]) if params[:genre].present?

    @forced_genre.presence
  end

  def effective_genre_terms
    if params[:genre].present?
      normalized = normalized_genre_param(params[:genre])

      if AREA_GENRE_MAP.key?(normalized)
        Array(AREA_GENRE_MAP[normalized][:terms]).map(&:to_s).map(&:strip).reject(&:blank?).uniq
      else
        [ normalized ].map(&:to_s).map(&:strip).reject(&:blank?).uniq
      end
    elsif @forced_genre_terms.present?
      @forced_genre_terms.map(&:to_s).map(&:strip).reject(&:blank?).uniq
    else
      [ effective_genre_param ].map(&:to_s).map(&:strip).reject(&:blank?).uniq
    end
  end

  def normalized_genre_param(value)
    raw = value.to_s.strip
    return raw if raw.blank?

    if AREA_GENRE_MAP.key?(raw)
      raw
    else
      AREA_GENRE_MAP.find { |_slug, config| config[:label] == raw }&.first || raw
    end
  end

  def effective_station_query
    return @forced_station_label if @forced_station_label.present?
    return @forced_station_keyword if @forced_station_keyword.present?

    params[:station].to_s.strip
  end

  def normalized_smoking_area_param
    value = request.path_parameters[:smoking_area].presence || params[:smoking_area].to_s.strip
    return "all_smoking" if value == "smoking_allowed"

    value
  end

  def normalized_sort_param
    value = params[:sort].to_s.strip
    return "recommended" if value.blank?
    return value if SORT_OPTIONS.include?(value)

    "recommended"
  end

  def open_now_only_param?
    ActiveModel::Type::Boolean.new.cast(params[:open_now_only]) ||
      ActiveModel::Type::Boolean.new.cast(params[:open_now])
  end

  def cleaned_listing_query
  request.query_parameters.to_h.except("page", "commit").each_with_object({}) do |(key, value), hash|
    next if value.blank?
    next if station_route_request? && key == "station"
    next if genre_route_request? && key == "genre"
    next if request.path_parameters[:smoking_area].present? && key == "smoking_area"

    hash[key] = value
  end
end

  def pagination_params_for_links
  (@listing_query || {}).merge(per: @per)
end

def pagination_base_path
  request.path
end

  def normalized_keyword_query(value)
    value.to_s
         .unicode_normalize(:nfkc)
         .tr(FULLWIDTH_SPACE, " ")
         .downcase
         .gsub(/\s+/, " ")
         .strip
  end

  def sort_shop_records(records, sort_key, open_now_map = {}, recommendation: nil, limit: nil)
    ShopListingOrder.new(sort_key, recommendation: recommendation).sort(records, open_now_map: open_now_map, limit: limit)
  end

  def umeda_nav_links
    [
      { label: "梅田すべて", path: umeda_path },
      { label: "梅田で席で喫煙可", path: umeda_smoking_path("all_smoking") },
      { label: "梅田で喫煙所あり", path: umeda_smoking_path("separated") },
      { label: "梅田の居酒屋", path: umeda_genre_path("izakaya") },
      { label: "梅田のバー", path: umeda_genre_path("bar") },
      { label: "梅田の焼肉", path: umeda_genre_path("yakiniku") },
      { label: "梅田の焼鳥", path: umeda_genre_path("yakitori") },
      { label: "梅田の海鮮", path: umeda_genre_path("seafood") },
      { label: "梅田の寿司", path: umeda_genre_path("sushi") },
      { label: "梅田のカフェ", path: umeda_genre_path("cafe") },
      { label: "梅田のバル", path: umeda_genre_path("bal") },
      { label: "梅田のビストロ", path: umeda_genre_path("bistro") },
      { label: "梅田のワインバー", path: umeda_genre_path("wine-bar") }
    ]
  end

  def namba_nav_links
    [
      { label: "難波すべて", path: namba_path },
      { label: "難波で席で喫煙可", path: namba_smoking_path("all_smoking") },
      { label: "難波で喫煙所あり", path: namba_smoking_path("separated") },
      { label: "難波の居酒屋", path: namba_genre_path("izakaya") },
      { label: "難波のバー", path: namba_genre_path("bar") },
      { label: "難波の焼肉", path: namba_genre_path("yakiniku") },
      { label: "難波の焼鳥", path: namba_genre_path("yakitori") },
      { label: "難波の海鮮", path: namba_genre_path("seafood") },
      { label: "難波の寿司", path: namba_genre_path("sushi") },
      { label: "難波のカフェ", path: namba_genre_path("cafe") },
      { label: "難波のバル", path: namba_genre_path("bal") },
      { label: "難波のビストロ", path: namba_genre_path("bistro") },
      { label: "難波のワインバー", path: namba_genre_path("wine-bar") }
    ]
  end

  def umeda_station_nav_links
    [
      { label: "大阪駅周辺", path: umeda_station_path("osaka") },
      { label: "梅田駅周辺", path: umeda_station_path("umeda") },
      { label: "東梅田駅周辺", path: umeda_station_path("higashi-umeda") },
      { label: "西梅田駅周辺", path: umeda_station_path("nishi-umeda") }
    ]
  end

  def namba_station_nav_links
    [
      { label: "なんば駅周辺", path: namba_station_path("namba") },
      { label: "難波駅周辺", path: namba_station_path("nanba") },
      { label: "JR難波駅周辺", path: namba_station_path("jr-namba") },
      { label: "大阪難波駅周辺", path: namba_station_path("osaka-namba") }
    ]
  end
end
