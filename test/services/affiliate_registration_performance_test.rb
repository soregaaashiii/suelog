require "test_helper"

class AffiliateRegistrationPerformanceTest < ActiveSupport::TestCase
  [["hotpepper_api", HotpepperApiBatch], ["gurunavi_csv", GurunaviCsvBatch]].each do |prefix, batch_class|
    test "#{prefix} summary matches existing scopes across states and overlapping match states" do
      batch = batch_class.create!(filename: "summary", sha256: "test", source_bytes: "", matching_basis: "shop")
      row = batch.rows.create!(line_number: 1)
      states = %w[pending confirmed applied skipped rolled_back rollback_conflict excluded held url_conflict conflict]
      classifications = %w[bulk review unmatched registered conflict]
      classifications.product(states).each_with_index do |(classification, state), index|
        target = batch.targets.create!(shop_id: 100_000 + index, classification:, state:, confidence: [400,300,200,100,50,0][index % 6])
        next if index % 7 == 0
        match_state = states[index % states.size]
        target.matches.create!("#{prefix}_row_id" => row.id, shop_id: target.shop_id, classification: "review", state: match_state,
          reason: index.even? ? "同じ#{batch.targets.klass.registration_provider_label}URLが他店舗に登録済みです" : "別の競合")
        target.matches.create!("#{prefix}_row_id" => batch.rows.create!(line_number: index + 2).id,
          shop_id: target.shop_id, classification: "review", state: states[(index + 3) % states.size])
      end
      legacy = legacy_scopes(batch, prefix)
      legacy.each do |group, scope|
        assert_equal scope.order(:id).pluck(:id), batch.targets.public_send(group).order(:id).pluck(:id), group
      end
      queries = []
      summary = nil
      ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] if args.last[:sql].include?("target_facts") }, "sql.active_record") do
        summary = AffiliateRegistration::TargetSummary.new(batch)
      end
      assert_equal 1, queries.size
      expected = batch.targets.unregistered.group(:classification).count
      %w[registered held excluded].each { |group| expected[group] = batch.targets.public_send(group).count }
      assert_equal expected, summary.counts.to_h
      assert_equal batch.targets.unregistered.count, summary.unregistered_count
      assert_equal batch.targets.url_conflicts.count, summary.url_conflict_count
      ids = batch.targets.klass.reflect_on_association(:matches).klass.where("#{prefix}_target_id" => batch.targets.select(:id)).select("#{prefix}_target_id")
      assert_equal batch.targets.where(id: ids).group(:confidence).count, summary.candidate_confidence_counts.to_h
      assert_equal batch.targets.unregistered.where(id: ids).group(:confidence).count, summary.remaining_confidence_counts.to_h
      # Summaries must be fresh after a registration; no stale cache.
      target = batch.targets.unregistered.first
      target.update!(state: "applied")
      assert_equal batch.targets.registered.count, AffiliateRegistration::TargetSummary.new(batch).counts["registered"]
    end

    test "#{prefix} optimized pages preserve exact view ordering across tiers and page boundaries" do
      batch = batch_class.create!(filename: "pages", sha256: "test", source_bytes: "", matching_basis: "shop")
      row = batch.rows.create!(line_number: 1)
      Shop.insert_all!(95.times.map { |index| { id: 200_000 + index, name: "並び順#{index}", address: "大阪府", genre: "カフェ" } })
      95.times do |index|
        target = batch.targets.create!(shop_id: 200_000 + index, classification: "review",
          confidence: index < 55 ? 400 : index < 75 ? 300 : 900)
        target.matches.create!("#{prefix}_row_id" => row.id, shop_id: target.shop_id, classification: "review", state: "pending") if index < 75
        ((index * 7) % 11).times { PageView.create!(shop_id: target.shop_id, path: "/shops/#{target.shop_id}", is_bot: index.even? ? nil : false) }
        PageView.create!(shop_id: target.shop_id, path: "/shops/#{target.shop_id}", is_bot: true)
      end
      %w[unregistered registered excluded held].each_with_index do |group, i|
        if i.positive?
          batch.targets.limit(12).each { |target| target.update!(state: {"registered" => "applied", "excluded" => "excluded", "held" => "held"}.fetch(group)) }
        end
        scope = batch.targets.public_send(group)
        (1..3).each do |page|
          old = original_page(scope, prefix, group == "unregistered" ? "" : group, page)
          view_queries = []
          current = nil
          ActiveSupport::Notifications.subscribed(->(*args) { view_queries << args.last[:sql] if args.last[:sql].include?('FROM "page_views"') }, "sql.active_record") do
            current = AffiliateRegistration::TargetPage.call(scope, prefix:, group: group == "unregistered" ? "" : group, page:)
          end
          view_queries.each do |sql|
            assert_includes sql, '"page_views"."shop_id" IN', "view aggregation must be limited to relevant shops"
            refute_match(/"page_views"\."shop_id" IN \(SELECT/, sql, "do not rerun target eligibility inside access aggregation")
          end
          assert_equal old.map { |t| [t.id, t.access_count.to_i] }, current.map { |t| [t.id, t.access_count.to_i] }, "#{group} page #{page}"
          assert current.all? { |target| target.association(:matches).loaded? }
        end
      end
    end
  end

  private

  # Retain the pre-optimization queries as an independent equivalence oracle.
  def legacy_scopes(batch, prefix)
    table = "#{prefix}_targets"
    scope = batch.targets
    registered = scope.where("#{table}.state IN ('applied', 'skipped', 'rollback_conflict') OR (#{table}.classification = 'registered' AND #{table}.state != 'rolled_back') OR EXISTS (SELECT 1 FROM #{prefix}_matches WHERE #{prefix}_matches.#{prefix}_target_id = #{table}.id AND #{prefix}_matches.state IN ('applied', 'skipped', 'rollback_conflict'))")
    matches = scope.klass.reflect_on_association(:matches).klass
    old_conflicts = matches.where(state: "conflict", reason: "同じ#{scope.klass.registration_provider_label}URLが他店舗に登録済みです").select("#{prefix}_target_id")
    url_conflicts = scope.where(state: "url_conflict").or(scope.where(id: old_conflicts)).where.not(state: %w[excluded held]).where.not(id: registered.select(:id))
    {registered: registered, held: scope.where(state: "held").where.not(id: registered.select(:id)),
      excluded: scope.where(state: "excluded").where.not(id: registered.select(:id)), url_conflicts: url_conflicts,
      unregistered: scope.where.not(id: registered.select(:id)).where.not(state: %w[excluded held]).where.not(id: url_conflicts.select(:id))}
  end

  def original_page(scope, prefix, group, page)
    access = PageView.where(is_bot: [false, nil]).where.not(shop_id: nil).group(:shop_id).select("shop_id, COUNT(*) AS views_count")
    scope.joins("LEFT JOIN (#{access.to_sql}) csv_access ON csv_access.shop_id = #{prefix}_targets.shop_id")
      .select("#{prefix}_targets.*", "COALESCE(csv_access.views_count, 0) AS access_count")
      .order(Arel.sql(AffiliateRegistration::Ordering.call(prefix, group))).offset((page - 1) * 50).limit(50).to_a
  end
end
