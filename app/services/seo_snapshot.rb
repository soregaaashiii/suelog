# frozen_string_literal: true

require "zlib"
require "tempfile"
require "fileutils"

# A deployment artifact refreshed by one background task. HTTP requests only
# read a complete generation; expiry and cache eviction never run a full scan.
class SeoSnapshot
  class Unavailable < StandardError; end
  VERSION = 4
  DATABASE_LOCKS = { runtime: 774239105, deploy: 774239106 }.freeze
  INTERVAL = 5.minutes
  REQUIRED_SECTIONS = %i[index_policy area_master genre_master geography geography_canonicals article_publication facet_decisions discovery discovery_decisions legacy article_references catalog_rows sitemap_index sitemap_pages sitemap_facets listing_signals].freeze
  @load_lock = Mutex.new
  @refresh_lock = Mutex.new
  @mark_lock = Mutex.new

  class CooperativeWriter
    def initialize(writer)
      @writer, @bytes = writer, 0
    end
    def write(bytes)
      result = @writer.write(bytes)
      @bytes += bytes.bytesize
      if @bytes >= 65_536
        @bytes = 0
        SeoRefreshBudget.checkpoint
      end
      result
    end
  end

  class << self
    def path = (Thread.current[:seo_snapshot_directory] || Rails.root.join("tmp/seo_snapshot")).join("current-v#{VERSION}.marshal.gz")
    def dirty_path = path.dirname.join("dirty")
    def strict? = Rails.env.production? || Thread.current[:seo_snapshot_strict] == true
    def builder = Thread.current[:seo_snapshot_builder]
    def current_read = Thread.current[:seo_snapshot_read]

    def fetch(section)
      return builder.fetch(section) { yield } if builder
      return read.fetch("sections").fetch(section) if strict?
      building { fetch(section) { yield } }
    end

    def building(previous_generation: nil, checkpoint: nil)
      previous = builder
      Thread.current[:seo_snapshot_builder] = SeoSnapshotSource.new(previous: previous_generation, checkpoint: checkpoint) unless previous
      yield
    ensure
      Thread.current[:seo_snapshot_builder]&.close unless previous
      Thread.current[:seo_snapshot_builder] = previous
    end

    def pinned
      previous = Thread.current[:seo_snapshot_read]
      yield
    ensure
      Thread.current[:seo_snapshot_read] = previous
    end

    def read
      return Thread.current[:seo_snapshot_read] if Thread.current[:seo_snapshot_read]
      signature = file_signature
      value = @load_lock.synchronize do
        # A publisher can replace the file between the initial stat and this lock.
        signature = file_signature if @generation.nil? || @signature != signature
        if @generation.nil? || @signature != signature
          begin
            loaded = Zlib::GzipReader.open(path) { |file| Marshal.load(file.read) }
            validate!(loaded)
            @generation, @signature = freeze_tree(loaded), signature
          rescue Zlib::Error, EOFError, TypeError, ArgumentError, Unavailable => e
            raise Unavailable, "SEO snapshot unavailable: #{e.class}" unless @generation
            Rails.logger.warn("[SeoSnapshot] retaining previous generation class=#{e.class}")
          end
        end
        @generation
      end
      Thread.current[:seo_snapshot_read] = value
    rescue Errno::ENOENT
      # Never return an empty inventory or generate it inside an HTTP request.
      raise Unavailable, "SEO snapshot has not been prepared" unless @generation
      Thread.current[:seo_snapshot_read] = @generation
    end

    def refresh!(required: false)
      locked = @refresh_lock.try_lock
      return false unless locked
      FileUtils.mkdir_p(path.dirname)
      File.open(path.dirname.join("refresh.lock"), File::RDWR | File::CREAT, 0o600) do |lock|
        return false unless lock.flock(File::LOCK_EX | File::LOCK_NB)
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          postgres = connection.adapter_name == "PostgreSQL"
          # A Render build publishes into its own filesystem on a separate
          # instance. Serialize builds with builds, not with a traffic-throttled
          # old runtime refresh. The file lock still protects each output path.
          database_lock = DATABASE_LOCKS.fetch(required ? :deploy : :runtime)
          acquired = !postgres || acquire_database_lock(connection, wait: required, lock_id: database_lock)
          raise Unavailable, "another SEO refresh is running" if required && !acquired
          return false unless acquired
          begin
            checkpoint = SeoSnapshotCheckpoint.new
            generation = if postgres
              connection.transaction(requires_new: true) do
                connection.execute("SET TRANSACTION READ ONLY")
                connection.execute("SET LOCAL statement_timeout = '5s'")
                connection.execute("SET LOCAL idle_in_transaction_session_timeout = '15min'")
                build(previous_generation: required ? nil : @generation, checkpoint: checkpoint)
              end
            else
              build(previous_generation: required ? nil : @generation, checkpoint: checkpoint)
            end
            publish(generation)
            true
          rescue Unavailable
            # A semantically invalid checkpoint must not poison every retry.
            checkpoint&.invalidate!
            raise
          ensure
            connection.select_value("SELECT pg_advisory_unlock(#{database_lock})") if postgres && acquired
          end
        end
      end
    ensure
      @refresh_lock.unlock if locked
    end

    def build(previous_generation: nil, checkpoint: nil)
      started = Time.current.utc
      gc_started = GC.stat(:time)
      building(previous_generation: previous_generation, checkpoint: checkpoint) do
        source = builder
        directory = GeographicDirectory.new
        PublicListingSignals.snapshot
        SeoIndexPolicy.snapshot
        SeoAreaMaster.snapshot
        SeoGenreMaster.snapshot
        directory.statistics
        directory.master_canonicals
        directory.article_published?(directory.definition("region", directory.regions.keys.first))
        GeographicFacets.new(directory).send(:decisions)
        discovery = ShopDiscoveryPages.new(directory)
        discovery.snapshot
        discovery.decisions
        LegacySeoPages.new.snapshot
        ArticlePageLinks.new(directory).send(:references)
        SeoPageCatalog.new(directory).rows
        sitemap = PublicSitemap.new
        sitemap.index
        sitemap.pages
        sitemap.facets
        generation = { "version" => VERSION, "source_started_at" => started, "built_at" => Time.current.utc,
          "source_shop_count" => source.public_rows.size, "source_rows_digest" => source.source_rows_digest,
          "reused_sections" => source.reused_sections, "sections" => source.sections }
        Rails.logger.info("[SeoSnapshotBuild] #{ { process_gc_ms: GC.stat(:time) - gc_started }.to_json}")
        generation
      end
    end

    def publish(generation)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      gc_started = GC.stat(:time)
      validate!(generation)
      FileUtils.mkdir_p(path.dirname)
      temp = Tempfile.new("generation", path.dirname)
      temp.binmode
      begin
        writer = Zlib::GzipWriter.new(temp, Zlib::BEST_SPEED)
        Marshal.dump(generation, CooperativeWriter.new(writer))
        writer.finish
        serialized = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        temp.flush
        temp.fsync
        temp_path = temp.path
        temp.close
        # Prepare immutable data in the refresh thread, never in the first
        # visitor after a refresh. Existing pinned readers keep their generation.
        prepared = freeze_tree(generation)
        frozen_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @load_lock.synchronize do
          File.rename(temp_path, path)
          @generation, @signature = prepared, file_signature
        end
      ensure
        temp.close! if temp
      end
      File.unlink(dirty_path) if dirty_path.exist? && dirty_path.mtime <= generation.fetch("source_started_at")
      Rails.logger.info("[SeoSnapshot] published shops=#{generation.fetch('source_shop_count')} sections=#{generation.fetch('sections').size} reused=#{Array(generation['reused_sections']).join(',')} seconds=#{(generation.fetch('built_at') - generation.fetch('source_started_at')).round(2)}")
      Rails.logger.info("[SeoSnapshotPublication] #{ { serialize_ms: ((serialized - started) * 1000).round(1), prepare_ms: ((frozen_at - serialized) * 1000).round(1), gc_ms: GC.stat(:time) - gc_started }.to_json}")
    end

    def mark_dirty
      return unless strict?
      @mark_lock.synchronize do
        return if @marked_at && @marked_at > 1.second.ago && dirty_path.exist?
        FileUtils.mkdir_p(path.dirname)
        FileUtils.touch(dirty_path)
        @marked_at = Time.current
      end
    rescue SystemCallError => e
      Rails.logger.warn("[SeoSnapshot] dirty marker failed class=#{e.class}")
    end

    def due?
      pinned do
        generation = read
        generation.fetch("built_at") < INTERVAL.ago ||
          (dirty_path.exist? && dirty_path.mtime > generation.fetch("source_started_at") && generation.fetch("built_at") < 30.seconds.ago)
      end
    rescue Unavailable
      true
    end

    def clear_memory!
      @load_lock.synchronize { @generation = @signature = nil }
      Thread.current[:seo_snapshot_read] = nil
    end

    private

    def acquire_database_lock(connection, wait:, lock_id: DATABASE_LOCKS.fetch(:runtime))
      raise ArgumentError, "unknown SEO lock" unless DATABASE_LOCKS.value?(lock_id)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 120
      recovery_checked = false
      loop do
        acquired = ActiveModel::Type::Boolean.new.cast(connection.select_value("SELECT pg_try_advisory_lock(#{lock_id})"))
        return true if acquired
        return false unless wait && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        unless recovery_checked
          SeoSnapshotLockRecovery.recover(connection, lock_id: lock_id)
          recovery_checked = true
        end
        # Wait only for the same type of work; HTTP requests continue to use
        # the complete prior artifact and never wait on either database lock.
        sleep 2
      end
    end

    def validate!(value)
      valid = value.is_a?(Hash) && value["version"] == VERSION && value["sections"].is_a?(Hash) &&
        (REQUIRED_SECTIONS - value["sections"].keys).empty? && value["built_at"].respond_to?(:utc) && value["source_started_at"].respond_to?(:utc)
      raise Unavailable, "incomplete SEO snapshot" unless valid
      sections = value.fetch("sections")
      scalar_hashes = REQUIRED_SECTIONS - %i[area_master catalog_rows sitemap_index sitemap_pages sitemap_facets]
      valid = value["source_shop_count"].is_a?(Integer) && value["source_shop_count"] >= 0 &&
        value["source_rows_digest"].to_s.match?(/\A[0-9a-f]{64}\z/) &&
        scalar_hashes.all? { |key| sections[key].is_a?(Hash) } && sections[:area_master].is_a?(Array) &&
        sections[:catalog_rows].is_a?(Array) && sections[:catalog_rows].all? { |row| row.is_a?(Hash) } &&
        %w[region station].all? { |kind| sections[:geography][kind].is_a?(Hash) } &&
        sections[:index_policy]["verified_ids"].is_a?(Array) && sections[:index_policy]["reviews"].is_a?(Hash)
      raise Unavailable, "invalid SEO snapshot structure" unless valid
      sections[:geography].each_value do |entries|
        entries.each_value do |data|
          raise Unavailable, "inconsistent SEO shop counts" unless valid_stats?(data)
          raise Unavailable, "invalid SEO facets" unless data["facets"].is_a?(Hash) && data["facets"].each_value.all? { |facet| valid_stats?(facet) }
        end
      end
      raise Unavailable, "invalid sitemap index" unless valid_sitemap?(sections[:sitemap_index], "sitemapindex")
      %i[sitemap_pages sitemap_facets].each do |section|
        chunks = sections[section].is_a?(Array) ? sections[section] : [ sections[section] ]
        raise Unavailable, "invalid sitemap section" unless chunks.all? { |xml| valid_sitemap?(xml, "urlset") }
      end
    end

    def valid_stats?(data)
      data.is_a?(Hash) && data["count"].is_a?(Integer) && data["count"] >= 0 &&
        (data["ids"].is_a?(Array) || data["ids"].is_a?(SeoIdSet)) && data["ids"].size == data["count"]
    end

    # Streaming XML validation avoids building another complete sitemap DOM.
    def valid_sitemap?(xml, root)
      return false unless xml.is_a?(String) && xml.bytesize.between?(1, 50 * 1024 * 1024)
      seen_root, count = false, 0
      Nokogiri::XML::Reader(xml, nil, nil, Nokogiri::XML::ParseOptions::STRICT | Nokogiri::XML::ParseOptions::NONET).each do |node|
        return false if node.node_type == 10 # No DTD/external entity declarations.
        next unless node.node_type == 1
        if node.depth.zero?
          return false unless node.name == root && node.namespace_uri == PublicSitemap::NAMESPACE
          seen_root = true
        elsif node.depth == 1
          count += 1
          return false if count > 50_000
        end
      end
      seen_root
    rescue Nokogiri::XML::SyntaxError
      false
    end

    def freeze_tree(value)
      # Only roots of the preceding, fully deep-frozen generation are trusted.
      # A merely frozen new container can still have mutable children.
      trusted = {}.compare_by_identity
      @generation&.fetch("sections")&.each_value { |section| trusted[section] = true }
      freeze_value(value, trusted)
    end

    def freeze_value(value, trusted)
      return value if trusted.key?(value)
      count = 0
      case value
      when Hash
        value.each do |key, item|
          freeze_value(key, trusted)
          freeze_value(item, trusted)
          count += 1
          SeoRefreshBudget.checkpoint if (count % 64).zero?
        end
      when Array
        value.each do |item|
          freeze_value(item, trusted)
          count += 1
          SeoRefreshBudget.checkpoint if (count % 64).zero?
        end
      end
      value.freeze
    end

    def file_signature
      stat = path.stat
      [ stat.ino, stat.size, stat.mtime.to_r ]
    end
  end
end
