# frozen_string_literal: true

# Build-time source shared by every SEO aggregate. Bounded primary-key reads;
# no large DISTINCT closure joins and no extra public-shop scan for legacy URLs.
class SeoSnapshotSource
  BATCH_SIZE = 500
  attr_reader :sections

  def initialize
    @sections = {}
  end

  def public_rows
    @public_rows ||= begin
      columns = ([:id, :approved, :on_hold, :keyword_station_text] + ShopDiscoveryConditions::COLUMNS).uniq
      rows = []
      Shop.public_listing.reorder(nil).in_batches(of: BATCH_SIZE) do |batch|
        batch.pluck(*columns).each do |values|
          row = columns.zip(values).to_h
          row[:seo_genre_tokens] = ShopGenreFilter.tokens(row[:genre], row[:genre_other])
          rows << row
        end
      end
      rows
    end
  end

  def approved_rows = @approved_rows ||= public_rows.select { |row| row[:approved] && !row[:on_hold] }

  def memberships(model, node_column, closure_model, node_ids)
    return {} if node_ids.empty?
    ancestors = Hash.new { |hash, key| hash[key] = [] }
    node_ids.each_slice(BATCH_SIZE) do |ids|
      closure_model.where(ancestor_id: ids).pluck(:ancestor_id, :descendant_id).each do |ancestor, descendant|
        ancestors[descendant] << ancestor
      end
    end
    result = Hash.new { |hash, key| hash[key] = Set.new }
    approved_rows.map { |row| row.fetch(:id) }.each_slice(BATCH_SIZE) do |ids|
      model.where(shop_id: ids).pluck(node_column, :shop_id).each do |descendant, shop|
        ancestors.fetch(descendant, []).each { |ancestor| result[ancestor] << shop }
      end
    end
    result.transform_values { |ids| ids.to_a.sort }
  end
end
