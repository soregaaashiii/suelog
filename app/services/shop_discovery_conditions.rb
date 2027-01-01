# frozen_string_literal: true

# Conservative classifiers shared by cached counts and current listing queries.
class ShopDiscoveryConditions
  COLUMNS = %i[name area genre genre_other address nearest_station private_room_type all_you_can_drink_type budget_range opening_hours_json opening_hours_text smoking_area smoking_type smoking_area_2 smoking_type_2 smoking_condition_schedules smoking_unverified].freeze
  CHAINS = {
    "doutor" => { label: "ドトール", names: ["ドトールコーヒーショップ", "ドトール"] },
    "komeda" => { label: "コメダ珈琲店", names: ["コメダ珈琲店", "珈琲所コメダ珈琲店", "珈琲所 コメダ珈琲店"] },
    "torikizoku" => { label: "鳥貴族", names: ["鳥貴族"] },
    "veloce" => { label: "カフェ・ベローチェ", names: ["カフェ・ベローチェ", "カフェベローチェ", "ベローチェ"] }
  }.freeze

  def self.chain(row)
    name = row[:name].to_s.unicode_normalize(:nfkc).strip
    return if name.match?(/好き|風カフェ|の隣|跡地/)
    CHAINS.find do |_slug, config|
      config[:names].any? do |brand|
        normalized = brand.unicode_normalize(:nfkc)
        name == normalized || (name.start_with?(normalized) && name.delete_prefix(normalized).match?(/\A[\s(・]|店(?:\s|[（(]|\z)/))
      end
    end&.first
  end

  def self.smoking?(row)
    rules = row[:smoking_condition_schedules].to_h
    advanced = rules.values.any? { |rule| rule.to_h["mode"].present? || rule.to_h["situation_note"].present? }
    conditions = [[row[:smoking_area], row[:smoking_type]]]
    conditions << [row[:smoking_area_2], row[:smoking_type_2]] if advanced
    conditions.any? { |area, type| [0, 1, "separated", "all_smoking"].include?(area) && [0, 1, 2, "both_ok", "electronic_only", "paper_only"].include?(type) }
  end

  def self.keys(row)
    return [] unless smoking?(row)
    keys = []
    keys << "smoking/paper" if GeographicFacets.smoking_keys(row).include?("smoking/paper")
    if [2, 3, "semi_private_room", "full_private_room"].include?(row[:private_room_type])
      keys << "equipment/private-room"
      keys << "equipment/private-room-izakaya" if ShopGenreFilter.tokens(row[:genre], row[:genre_other]).include?("居酒屋")
    end
    keys << "equipment/semi-private-room" if [2, "semi_private_room"].include?(row[:private_room_type])
    keys << "equipment/all-you-can-drink" if [2, "has_all_you_can_drink"].include?(row[:all_you_can_drink_type])
    keys << "hours/daytime" if daytime?(row)
    keys << "hours/late-night" if late_night?(row)
    keys << "budget/under-3000" if budget_upper(row[:budget_range])&.<=(3000)
    chain_slug = chain(row)
    keys << "chain/#{chain_slug}" if chain_slug
    keys
  end

  def self.budget_upper(raw)
    text = raw.to_s.unicode_normalize(:nfkc).delete(",").strip
    return if text.blank? || text.match?(/不明|未設定|相談|以上|より|から/)
    ranges = text.scan(/(?:[¥￥]?\s*\d+\s*)?[〜～~\-−ー]\s*[¥￥]?\s*(\d+)/).flatten
    return ranges.map(&:to_i).max if ranges.any? && !text.match?(/[〜～~\-−ー]\s*\z/)
    match = text.match(/\A[¥￥]?\s*(\d+)\s*円?\s*(?:以下|まで)\z/)
    match && match[1].to_i
  end

  def self.daytime?(row)
    registered_windows(row).any? { |start, finish| [[660, 900], [2100, 2340]].any? { |a, b| start < b && finish > a } }
  end

  def self.registered_windows(row)
    schedule = row[:opening_hours_json].to_h
    schedule = OpeningHoursParser.parse_legacy_text(row[:opening_hours_text]) if schedule.empty?
    schedule.values.flat_map do |day|
      day = day.to_h.stringify_keys
      next [] if ActiveModel::Type::Boolean.new.cast(day["closed"])
      pairs = ActiveModel::Type::Boolean.new.cast(day["break_enabled"]) ?
        [[day["open"], day["break_start"]], [day["break_end"], day["close"]]] : [[day["open"], day["close"]]]
      pairs.filter_map do |opening, closing|
        start, finish = minutes(opening), minutes(closing)
        next unless start && finish
        finish += 1440 if finish <= start
        [start, finish]
      end
    end
  end

  def self.late_night?(row)
    registered_windows(row).any? do |start, finish|
      [[0, 300], [1440, 1740]].any? { |a, b| start < b && finish > a }
    end
  end

  def self.minutes(value)
    match = value.to_s.match(/\A(\d{1,2}):([0-5]\d)\z/)
    match && match[1].to_i <= 29 ? match[1].to_i * 60 + match[2].to_i : nil
  end
end
