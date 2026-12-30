# frozen_string_literal: true

class AddBoundedPublicLookupIndexes < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  GEO_NAME = "idx_shops_public_coordinate_bounds"
  HOURS_NAME = "idx_shop_hours_weekday_range_shop"

  def up
    ensure_valid_index(:shops, GEO_NAME)
    ensure_valid_index(:shop_business_hour_windows, HOURS_NAME)
    predicate = "approved = TRUE AND on_hold = FALSE AND latitude IS NOT NULL AND longitude IS NOT NULL"
    options = connection.adapter_name == "PostgreSQL" ? { algorithm: :concurrently } : {}
    add_index :shops, %i[latitude longitude], name: GEO_NAME, where: predicate, if_not_exists: true, **options
    add_index :shop_business_hour_windows, %i[weekday opens_at_minute closes_at_minute shop_id], name: HOURS_NAME, if_not_exists: true, **options
  end

  def down
    options = connection.adapter_name == "PostgreSQL" ? { algorithm: :concurrently } : {}
    remove_index :shops, name: GEO_NAME, if_exists: true, **options
    remove_index :shop_business_hour_windows, name: HOURS_NAME, if_exists: true, **options
  end

  private

  def ensure_valid_index(table, name)
    return unless connection.adapter_name == "PostgreSQL"
    valid = select_value(<<~SQL)
      SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE c.relname = #{connection.quote(name)} AND n.nspname = current_schema()
    SQL
    remove_index table, name: name, algorithm: :concurrently if valid == false
  end
end
