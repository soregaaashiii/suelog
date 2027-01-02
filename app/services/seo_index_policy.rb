# frozen_string_literal: true

# Defaults never change automatically. A smaller page needs an explicit,
# recorded editorial review AND current user-confirmed shop data.
class SeoIndexPolicy
  DEFAULT_MINIMUM = 10

  def self.snapshot
    SeoSnapshot.fetch(:index_policy) do
      verified = []
      SeoSnapshot.builder.approved_rows.each { |row| verified << row.fetch(:id) if row[:smoking_unverified] == false }
      reviews = {}
      SeoPageSetting.where.not(publication_review: nil).in_batches(of: 500) do |batch|
        batch.pluck(:path, :publication_review).each { |path, review| reviews[path] = review if review.present? }
      end
      { "verified_ids" => verified.sort, "reviews" => reviews }
    end
  end

  def initialize
    @data = self.class.snapshot
    @verified = @data.fetch("verified_ids")
  end

  def eligible?(path, count:, ids: []) = reason(path, count: count, ids: ids) == "eligible"

  def reason(path, count:, ids: [])
    review = @data.fetch("reviews")[path]
    return "eligible" if count >= DEFAULT_MINIMUM && review&.fetch("retain_intent", nil) != "1"
    return "no_shops" if count.zero?
    return "insufficient_shops" unless review && review["approved"] == "1"
    minimum = review.fetch("minimum_shops").to_i
    return "insufficient_shops" unless (3..DEFAULT_MINIMUM).cover?(minimum) && count >= minimum
    confirmed = ids.count { |id| @verified.bsearch { |candidate| candidate >= id } == id }
    confirmed >= minimum && confirmed * 100 >= ids.size * 75 ? "eligible" : "review_quality"
  end

  def review(path) = @data.fetch("reviews")[path]

  def retain_intent?(path, canonical, ids:)
    review = self.review(path)
    return false unless review && review["retain_intent"] == "1" && eligible?(path, count: ids.size, ids: ids)
    intent = intent_signature(path)
    intent.any? && intent != intent_signature(canonical)
  end

  private

  def intent_signature(path)
    normalized = path.to_s.sub(%r{\A/chains/}, "/chain/")
    if normalized.end_with?("/equipment/private-room-izakaya")
      normalized = normalized.sub("/equipment/private-room-izakaya", "/genre/izakaya/equipment/private-room")
    end
    normalized.scan(%r{/(genre|smoking|equipment|hours|budget|chain)/([a-z0-9-]+)}).sort
  end
end
