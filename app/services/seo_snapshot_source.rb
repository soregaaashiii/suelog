# frozen_string_literal: true

require "digest"
require "json"

# Build-time source shared by every SEO aggregate. Bounded primary-key reads;
# no large DISTINCT closure joins and no extra public-shop scan for legacy URLs.
class SeoSnapshotSource
  BATCH_SIZE = 500
  DERIVED = %i[catalog_rows sitemap_index sitemap_pages sitemap_facets].freeze
  REUSABLE = [:geography, *DERIVED].freeze
  GEOGRAPHY_DEPENDENCIES = %i[area_master genre_master].freeze
  DEPENDENCIES = %i[index_policy area_master genre_master geography geography_canonicals article_publication facet_decisions discovery discovery_decisions legacy article_references].freeze
  attr_reader :sections, :reused_sections

  def initialize(previous: nil, checkpoint: nil)
    @sections, @reused_sections = {}, []
    @previous, @checkpoint = previous, checkpoint
  end

  def fetch(section)
    return @sections.fetch(section) if @sections.key?(section)
    if (section == :geography && reusable_geography?) || (DERIVED.include?(section) && reusable_inputs?)
      @reused_sections << section
      return @sections[section] = @previous.fetch("sections").fetch(section)
    end
    signature = checkpoint_signature(section) if @checkpoint && REUSABLE.include?(section)
    resumed = @checkpoint.read(section, signature) if signature
    if resumed
      @reused_sections << section
      Rails.logger.info("[SeoSnapshotCheckpoint] resumed section=#{section}")
      return @sections[section] = resumed
    end
    value = yield
    @checkpoint.write(section, signature, value) if signature
    @sections[section] = value
  end

  def checkpoint_signature(section)
    dependencies = section == :geography ? GEOGRAPHY_DEPENDENCIES : DEPENDENCIES
    return unless dependencies.all? { |key| @sections.key?(key) }
    sink = DigestWriter.new
    Marshal.dump([@checkpoint.implementation_signature, source_rows_digest, section,
      dependencies.map { |key| [key, @sections.fetch(key)] }], sink)
    sink.hexdigest
  end

  def source_rows_digest
    @source_rows_digest ||= begin
      sink = DigestWriter.new
      # Per-row encoding bounds temporary memory and ignores incidental Ruby
      # object sharing between independent database reads. Key order differences
      # may rebuild conservatively; they can never hide a data change.
      public_rows.each_with_index do |row, index|
        encoded = JSON.generate(row)
        sink.write("#{encoded.bytesize}:")
        sink.write(encoded)
        SeoRefreshBudget.checkpoint if (index % 64).zero?
      end
      sink.hexdigest
    end
  end

  # The fingerprint never builds one string containing the entire source.
  class DigestWriter
    def initialize = @digest = Digest::SHA256.new
    def write(bytes)
      @digest.update(bytes)
      bytes.bytesize
    end
    def hexdigest = @digest.hexdigest
  end

  def reusable_geography?
    return false unless @previous && @previous.fetch("sections").key?(:geography)
    @previous["source_rows_digest"] == source_rows_digest &&
      GEOGRAPHY_DEPENDENCIES.all? { |key| @sections.key?(key) && @previous.fetch("sections")[key] == @sections.fetch(key) }
  end

  def reusable_inputs?
    return @reusable_inputs if defined?(@reusable_inputs)
    return false unless @previous && DEPENDENCIES.all? { |key| @sections.key?(key) }
    prior = @previous.fetch("sections")
    @reusable_inputs = @previous["source_rows_digest"] == source_rows_digest &&
      DERIVED.all? { |key| prior.key?(key) } &&
      DEPENDENCIES.all? { |key| prior[key] == @sections.fetch(key) }
  end

  def public_rows
    @public_rows ||= begin
      columns = ([:id, :approved, :on_hold, :keyword_station_text] + ShopDiscoveryConditions::COLUMNS).uniq
      rows = SeoSourceRows.new
      @approved_row_count = 0
      @public_ids, @approved_ids = [], []
      cursor = nil
      loop do
        # Read the cursor from narrow public IDs, avoiding the broad OR scan
        # repeated by in_batches. Recheck live visibility in the same bounded
        # payload query as before; no rows are cached or inferred here.
        ids = PublicShopIdQuery.batch_ids(after: cursor, limit: BATCH_SIZE)
        break if ids.empty?
        Shop.public_listing.where(id: ids).reorder(:id).pluck(*columns).each do |values|
          row = columns.zip(values).to_h
          row[:seo_genre_tokens] = ShopGenreFilter.tokens(row[:genre], row[:genre_other])
          rows << row
          @public_ids << row.fetch(:id)
          if row[:approved] && !row[:on_hold]
            @approved_ids << row.fetch(:id)
            @approved_row_count += 1
          end
        end
        cursor = ids.last
        break if ids.size < BATCH_SIZE
      end
      @public_ids.freeze
      @approved_ids.freeze
      rows.seal
    rescue Exception
      rows&.close
      raise
    end
  end

  # Reuse IDs from the same fresh bounded read. An ID-only consumer must not
  # deserialize every schedule/address from the private spool file again.
  def public_ids
    public_rows
    @public_ids
  end

  def approved_ids
    public_rows
    @approved_ids
  end

  def approved_rows
    rows = public_rows
    @approved_rows ||= SeoSourceRows::View.new(rows, size: @approved_row_count, filter: ->(row) { row[:approved] && !row[:on_hold] })
  end

  def close
    @public_rows.close if @public_rows.respond_to?(:close)
  end

  def memberships(model, node_column, closure_model, node_ids)
    return {} if node_ids.empty?
    ancestors = Hash.new { |hash, key| hash[key] = [] }
    node_ids.each_slice(BATCH_SIZE) do |ids|
      closure_model.where(ancestor_id: ids).pluck(:ancestor_id, :descendant_id).each do |ancestor, descendant|
        ancestors[descendant] << ancestor
      end
    end
    result = Hash.new { |hash, key| hash[key] = SeoIdSet.new }
    approved_ids.each_slice(BATCH_SIZE) do |ids|
      # A shop can reach an ancestor through several reviewed descendants.
      # Deduplicate just this bounded batch, not every shop/node pair globally.
      targets = Hash.new { |hash, id| hash[id] = Set.new }
      model.where(shop_id: ids).pluck(node_column, :shop_id).each do |descendant, shop|
        ancestors.fetch(descendant, []).each { |ancestor| targets[shop] << ancestor }
      end
      ids.sort.each { |id| targets.fetch(id, []).each { |ancestor| result[ancestor] << id } }
    end
    result.transform_values(&:seal)
  end
end
