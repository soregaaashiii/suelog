# frozen_string_literal: true

class AddDetailedSmokingLookupIndex < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  NAME = "idx_shops_detailed_smoking_ids"
  # Match GeographicFacets#scope exactly, including legacy JSON formatting.
  # Do not include JSON payloads in index entries: only the small ID set is needed.
  PREDICATE = "approved = TRUE AND on_hold = FALSE AND NOT (smoking_condition_schedules IS NULL OR CAST(smoking_condition_schedules AS TEXT) IN ('{}', 'null'))"

  def up
    if connection.adapter_name == "PostgreSQL"
      valid = select_value(<<~SQL)
        SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relname = #{connection.quote(NAME)} AND n.nspname = current_schema()
      SQL
      remove_index :shops, name: NAME, algorithm: :concurrently if valid == false
    end
    options = connection.adapter_name == "PostgreSQL" ? { algorithm: :concurrently } : {}
    add_index :shops, :id, name: NAME, where: PREDICATE, if_not_exists: true, **options
  end

  def down
    options = connection.adapter_name == "PostgreSQL" ? { algorithm: :concurrently } : {}
    remove_index :shops, name: NAME, if_exists: true, **options
  end
end
