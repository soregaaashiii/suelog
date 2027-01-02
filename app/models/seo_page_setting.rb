# frozen_string_literal: true

class SeoPageSetting < ApplicationRecord
  has_many :revisions, class_name: "SeoPageRevision", dependent: :delete_all
  attr_readonly :path
  before_validation :normalize_metadata
  validates :path, presence: true, uniqueness: true
  validates :title, length: { maximum: 200 }
  validates :description, length: { maximum: 500 }
  validate :known_page
  validate :valid_publication_review
  after_commit { SeoSnapshot.mark_dirty if previous_changes.key?("publication_review") }

  def customized? = title.present? || description.present?
  def version_token = persisted? ? lock_version.to_s : "new"

  def effective(defaults)
    { title: title.presence || defaults.fetch(:title), description: description.presence || defaults.fetch(:description) }
  end

  def snapshot(defaults)
    { "title" => title, "description" => description, "publication_review" => publication_review,
      "effective_title" => effective(defaults).fetch(:title), "effective_description" => effective(defaults).fetch(:description) }
  end

  private

  def normalize_metadata
    self.title = title.to_s.squish.presence
    self.description = description.to_s.squish.presence
  end

  def valid_publication_review
    return if publication_review == {}
    review = publication_review
    valid_minimum = review.is_a?(Hash) && (review["minimum_shops"].to_s.match?(/\A[3-9]\z/) || (review["minimum_shops"].to_s == "10" && review["retain_intent"] == "1"))
    unless valid_minimum && review["approved"] == "1" &&
        %w[demand_evidence intent_evidence].all? { |key| review[key].is_a?(String) && review[key].strip.length.between?(10, 500) }
      errors.add(:publication_review, "は3〜9店舗（検索意図の個別審査時は10店舗も可）の明示承認と、需要・検索意図の根拠を各10〜500文字で記入してください")
    end
  end

  def known_page
    errors.add(:path, "はSEOページ一覧のURLを指定してください") unless GeographicPageMetadata.definition(path)
  end
end
