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

  def eligible?(path, count:, ids: [])
    return true if count >= DEFAULT_MINIMUM
    review = @data.fetch("reviews")[path]
    return false unless review && review["approved"] == "1"
    minimum = review.fetch("minimum_shops").to_i
    return false unless (3...DEFAULT_MINIMUM).cover?(minimum) && count >= minimum
    confirmed = ids.count { |id| @verified.bsearch { |candidate| candidate >= id } == id }
    confirmed >= minimum && confirmed * 100 >= ids.size * 75
  end

  def review(path) = @data.fetch("reviews")[path]
end
