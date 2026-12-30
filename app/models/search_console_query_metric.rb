class SearchConsoleQueryMetric < ApplicationRecord
  belongs_to :search_console_import
  enum :period, { current: 0, previous: 1 }, prefix: true
  validates :query, presence: true, length: { maximum: 2000 }
  validates :clicks, :impressions, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
