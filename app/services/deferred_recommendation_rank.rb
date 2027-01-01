# frozen_string_literal: true

# Array's lexicographic comparison only needs a date when distance, clicks and
# verification all tie. Preserve the full sort and every comparison result,
# instead of parsing every timestamp in thousands of discarded candidates.
class DeferredRecommendationRank
  def initialize(owner, method, argument)
    @owner, @method, @argument = owner, method, argument
  end

  def value
    @value ||= -@owner.send(@method, @argument)
  end

  def <=>(other)
    value <=> other.value
  end
end
