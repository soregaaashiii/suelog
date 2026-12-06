module AffiliateRegistrationTarget
  extend ActiveSupport::Concern

  included do
    scope :registered, -> { where(registration_registered_sql) }
    scope :held, -> { where(state: "held").where("NOT (#{registration_registered_sql})") }
    scope :excluded, -> { where(state: "excluded").where("NOT (#{registration_registered_sql})") }
    scope :url_conflicts, -> {
      where.not(state: %w[excluded held]).where("NOT (#{registration_registered_sql})")
        .where(registration_url_conflict_sql)
    }
    scope :unregistered, -> {
      where.not(state: %w[excluded held]).where("NOT (#{registration_registered_sql})")
        .where("NOT (#{registration_url_conflict_sql})")
    }
  end

  class_methods do
    def registration_registered_sql
      table = table_name
      prefix = table.delete_suffix("_targets")
      "#{table}.state IN ('applied', 'skipped', 'rollback_conflict') OR " \
        "(#{table}.classification = 'registered' AND #{table}.state != 'rolled_back') OR " \
        "EXISTS (SELECT 1 FROM #{prefix}_matches WHERE #{prefix}_matches.#{prefix}_target_id = #{table}.id " \
        "AND #{prefix}_matches.state IN ('applied', 'skipped', 'rollback_conflict'))"
    end

    def registration_url_conflict_sql
      table = table_name
      prefix = table.delete_suffix("_targets")
      reason = connection.quote("同じ#{registration_provider_label}URLが他店舗に登録済みです")
      "#{table}.state = 'url_conflict' OR EXISTS " \
        "(SELECT 1 FROM #{prefix}_matches WHERE #{prefix}_matches.#{prefix}_target_id = #{table}.id " \
        "AND #{prefix}_matches.state = 'conflict' AND #{prefix}_matches.reason = #{reason})"
    end
  end
end
