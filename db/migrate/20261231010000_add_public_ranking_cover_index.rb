# frozen_string_literal: true

class AddPublicRankingCoverIndex < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!
  NAME = "idx_shops_public_rank_cover"
  KEYS = %i[approved on_hold id].freeze
  INCLUDED = %i[hold_reason last_confirmed_on created_at].freeze

  def up
    if connection.adapter_name == "PostgreSQL"
      # A canceled concurrent build can leave an unusable index. Retry only
      # this migration's index, without touching table data or existing indexes.
      valid = select_value(<<~SQL)
        SELECT i.indisvalid FROM pg_index i
        JOIN pg_class c ON c.oid = i.indexrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relname = #{connection.quote(NAME)} AND n.nspname = current_schema()
      SQL
      remove_index :shops, name: NAME, algorithm: :concurrently if valid == false
      add_index :shops, KEYS, include: INCLUDED, name: NAME, algorithm: :concurrently, if_not_exists: true
    else
      add_index :shops, KEYS + INCLUDED, name: NAME, if_not_exists: true
    end
  end

  def down
    options = connection.adapter_name == "PostgreSQL" ? { algorithm: :concurrently } : {}
    remove_index :shops, name: NAME, if_exists: true, **options
  end
end
