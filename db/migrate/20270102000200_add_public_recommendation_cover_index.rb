# frozen_string_literal: true

class AddPublicRecommendationCoverIndex < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!
  NAME = "idx_shops_public_recommendation_cover"
  KEYS = %i[latitude longitude].freeze
  INCLUDED = %i[id genre genre_other smoking_area last_confirmed_on created_at].freeze
  PREDICATE = "approved = TRUE AND on_hold = FALSE AND latitude IS NOT NULL AND longitude IS NOT NULL"

  def up
    if connection.adapter_name == "PostgreSQL"
      valid = select_value(<<~SQL)
        SELECT i.indisvalid FROM pg_index i
        JOIN pg_class c ON c.oid = i.indexrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relname = #{connection.quote(NAME)} AND n.nspname = current_schema()
      SQL
      remove_index :shops, name: NAME, algorithm: :concurrently if valid == false
      add_index :shops, KEYS, include: INCLUDED, where: PREDICATE, name: NAME, algorithm: :concurrently, if_not_exists: true
    else
      add_index :shops, KEYS + INCLUDED, where: PREDICATE, name: NAME, if_not_exists: true
    end
  end

  def down
    options = connection.adapter_name == "PostgreSQL" ? { algorithm: :concurrently } : {}
    remove_index :shops, name: NAME, if_exists: true, **options
  end
end
