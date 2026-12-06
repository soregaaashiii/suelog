module AffiliateRegistration
  class TargetSummary
    attr_reader :counts, :unregistered_count, :url_conflict_count,
      :candidate_confidence_counts, :remaining_confidence_counts

    def initialize(batch)
      @batch = batch
      @counts = Hash.new(0)
      @unregistered_count = @url_conflict_count = 0
      @candidate_confidence_counts, @remaining_confidence_counts = Hash.new(0), Hash.new(0)
      aggregate
    end

    def total_for(group)
      return unregistered_count if group.blank?
      return url_conflict_count if group == "url_conflict"
      counts[group].to_i
    end

    private

    def aggregate
      klass = @batch.targets.klass
      table = klass.table_name
      prefix = table.delete_suffix("_targets")
      Ordering.call(prefix, "") # Validate the SQL identifiers against supported providers.
      connection = klass.connection
      conflict_reason = connection.quote("同じ#{klass.registration_provider_label}URLが他店舗に登録済みです")
      batch_column = "#{prefix}_batch_id"
      rows = connection.select_all(<<~SQL)
        WITH target_facts AS (
          SELECT id, state, classification, confidence,
            EXISTS (SELECT 1 FROM #{prefix}_matches m WHERE m.#{prefix}_target_id = #{table}.id) AS has_candidates,
            EXISTS (SELECT 1 FROM #{prefix}_matches m WHERE m.#{prefix}_target_id = #{table}.id
              AND m.state IN ('applied', 'skipped', 'rollback_conflict')) AS registered_match,
            EXISTS (SELECT 1 FROM #{prefix}_matches m WHERE m.#{prefix}_target_id = #{table}.id
              AND m.state = 'conflict' AND m.reason = #{conflict_reason}) AS conflict_match
          FROM #{table} WHERE #{batch_column} = #{Integer(@batch.id)}
        ), target_groups AS (
          SELECT classification, confidence, has_candidates,
            CASE
              WHEN state IN ('applied', 'skipped', 'rollback_conflict') OR
                (classification = 'registered' AND state != 'rolled_back') OR registered_match THEN 'registered'
              WHEN state = 'held' THEN 'held'
              WHEN state = 'excluded' THEN 'excluded'
              WHEN state = 'url_conflict' OR conflict_match THEN 'url_conflict'
              ELSE 'unregistered'
            END AS bucket
          FROM target_facts
        )
        SELECT bucket, classification, confidence, has_candidates, COUNT(*) AS total
        FROM target_groups GROUP BY bucket, classification, confidence, has_candidates
      SQL
      bucket_counts = Hash.new(0)
      rows.each do |row|
        count, score = row.fetch("total").to_i, row.fetch("confidence").to_i
        bucket = row.fetch("bucket")
        if bucket == "unregistered"
          @unregistered_count += count
          @counts[row.fetch("classification")] += count
        elsif bucket == "url_conflict"
          @url_conflict_count += count
        else
          bucket_counts[bucket] += count
        end
        if [true, 1, "t"].include?(row["has_candidates"])
          @candidate_confidence_counts[score] += count
          @remaining_confidence_counts[score] += count if bucket == "unregistered"
        end
      end
      %w[registered held excluded].each { |bucket| @counts[bucket] = bucket_counts[bucket] }
    end
  end
end
