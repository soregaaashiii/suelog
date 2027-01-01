# frozen_string_literal: true

# Request-owned view over adapter scalar arrays. Reviews remain in the existing
# shared snapshot; neither a full SQL Hash nor a merged Hash is needed per shop.
class ListingScalarRow
  EMPTY = {}.freeze

  def initialize(values, columns, statistics)
    @values, @columns, @statistics = values, columns, statistics
  end

  def id = @values.fetch(@columns.fetch("id"))

  def [](key)
    key = key.to_s
    if key == "created_at_sort" && !@columns.key?(key)
      @created_at_sort ||= self["created_at_rank_text"].to_s[0, 19].delete("- :").to_i
    elsif (index = @columns[key])
      @values[index]
    else
      @statistics.fetch(id, EMPTY)[key]
    end
  end

  # The all-open-hours filter still needs all schedule fields. Ordinary listing
  # ranking never materializes this Hash, and each request owns any memoization.
  def attributes
    @attributes ||= @columns.to_h { |key, index| [ key, @values[index] ] }.merge(@statistics.fetch(id, EMPTY))
  end
end
