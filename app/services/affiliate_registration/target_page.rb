module AffiliateRegistration
  class TargetPage
    def self.call(scope, prefix:, group:, page:)
      new(scope, prefix:, group:, page:).call
    end

    def initialize(scope, prefix:, group:, page:)
      @scope, @prefix, @group, @offset = scope, prefix, group, (page - 1) * 50
      @ordering = Ordering.call(prefix, group)
    end

    def call
      # Date-ordered tabs need view counts only for their 50 visible shops.
      if %w[registered excluded].include?(@group)
        targets = @scope.select("#{table}.*", "0 AS access_count").order(Arel.sql(@ordering))
          .offset(@offset).limit(50).includes(matches: row_association).to_a
        return targets if targets.empty?
        counts = views.where(shop_id: targets.map(&:shop_id)).group(:shop_id).count
        targets.each { |target| target[:access_count] = counts.fetch(target.shop_id, 0) }
        return targets
      end

      # Candidate presence and confidence precede views. Lower tiers cannot
      # enter this page, so never aggregate their (or unrelated shops') views.
      facts = @scope.select(:confidence, Arel.sql("#{candidate_rank} AS candidate_rank"))
      tiers = @scope.klass.unscoped.from("(#{facts.to_sql}) #{table}")
        .group(:candidate_rank, :confidence).order(Arel.sql("candidate_rank ASC, confidence DESC"))
        .pluck(:candidate_rank, :confidence, Arel.sql("COUNT(*)"))
      preceding = 0
      selected, first_offset = [], nil
      tiers.each do |rank, confidence, count|
        if preceding < @offset + 50 && preceding + count > @offset
          first_offset ||= preceding
          selected << "(#{candidate_rank} = #{Integer(rank)} AND #{table}.confidence = #{Integer(confidence)})"
        end
        preceding += count
      end
      return [] if selected.empty?

      eligible = @scope.where(selected.join(" OR "))
      # Materialize this small priority tier once. Keeping its correlated
      # candidate/status predicates inside the PageView subquery can make the
      # database repeat them while scanning the much larger access table.
      shop_ids = eligible.pluck(:shop_id)
      return [] if shop_ids.empty?
      access = views.where(shop_id: shop_ids).group(:shop_id).select("shop_id, COUNT(*) AS views_count")
      eligible.joins("LEFT JOIN (#{access.to_sql}) csv_access ON csv_access.shop_id = #{table}.shop_id")
        .select("#{table}.*", "COALESCE(csv_access.views_count, 0) AS access_count")
        .order(Arel.sql(@ordering)).offset(@offset - first_offset).limit(50)
        .includes(matches: row_association).to_a
    end

    private

    def table = "#{@prefix}_targets"
    def row_association = "#{@prefix}_row".to_sym
    def views = PageView.where("page_views.is_bot = FALSE OR page_views.is_bot IS NULL").where.not(shop_id: nil)
    def candidate_rank
      "CASE WHEN EXISTS (SELECT 1 FROM #{@prefix}_matches WHERE #{@prefix}_matches.#{@prefix}_target_id = #{table}.id) THEN 0 ELSE 1 END"
    end
  end
end
