# frozen_string_literal: true

# Registered facts only. No geocoding, API calls or inferred smoking permission.
class PublicShopFacts
  MUNICIPALITIES = JSON.parse(Rails.root.join("config/areas/municipalities.json").read).freeze
  DAYS = %w[monday tuesday wednesday thursday friday saturday sunday].freeze

  def self.prefecture(shop)
    address = shop.address.to_s.delete(" 　")
    MUNICIPALITIES.keys.find { |name| address.start_with?(name) }
  end

  def self.location(shop)
    address = shop.address.to_s.delete(" 　")
    if (prefecture = prefecture(shop))
      city = MUNICIPALITIES.fetch(prefecture).select { |name| address.delete_prefix(prefecture).start_with?(name) }.max_by(&:length)
      return "#{prefecture}#{city}"
    end
    shop.area.presence || Areas::StationName.extract(shop.nearest_station).presence
  end

  def self.smoking_allowed(shop)
    return false if shop.confirmed_non_smoking?
    return if shop.smoking_unverified? || shop.smoking_area != "all_smoking"
    return if shop.smoking_hours_text.present? || shop.smoking_condition_schedules.present? || shop.secondary_smoking_condition?
    return if shop.smoking_hours_unset_with_restriction?
    true
  end

  def self.opening_specifications(shop)
    DAYS.flat_map do |day|
      value = shop.opening_hours_data[day]
      next [] unless value.is_a?(Hash) && !ActiveModel::Type::Boolean.new.cast(value["closed"])
      pairs = if ActiveModel::Type::Boolean.new.cast(value["break_enabled"])
        [ [ value["open"], value["break_start"] ], [ value["break_end"], value["close"] ] ]
      else
        [ [ value["open"], value["close"] ] ]
      end
      next [] unless pairs.flatten.all? { |time| time.to_s.match?(/\A(?:[01]\d|2[0-3]):[0-5]\d\z/) }
      pairs.map do |opens, closes|
        { "@type" => "OpeningHoursSpecification", "dayOfWeek" => "https://schema.org/#{day.capitalize}", "opens" => opens, "closes" => closes }
      end
    end
  end
end
