# frozen_string_literal: true

# Offline/API export aggregation. Averages of URL CTRs or positions are not
# query-level metrics; preserve the observed numerators and impression weights.
class SearchConsoleQueryTotals
  def self.call(rows)
    result = {}
    rows.each do |row|
      clicks, impressions = Integer(row.clicks), Integer(row.impressions)
      raise ArgumentError, "invalid search metrics" if clicks.negative? || impressions.negative? || clicks > impressions
      totals = result[row.keys.first] ||= { clicks: 0, impressions: 0, weighted_position: 0.0, position_weight: 0 }
      totals[:clicks] += clicks
      totals[:impressions] += impressions
      if row.position && impressions.positive?
        totals[:weighted_position] += Float(row.position) * impressions
        totals[:position_weight] += impressions
      end
    end
    result.each_value do |totals|
      totals[:ctr] = totals[:impressions].positive? ? totals[:clicks].fdiv(totals[:impressions]) : nil
      weight = totals.delete(:position_weight)
      weighted = totals.delete(:weighted_position)
      totals[:position] = weight.positive? ? weighted / weight : nil
    end
    result
  end
end
