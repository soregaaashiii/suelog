class AddPublicNavigationIndexes < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    options = { if_not_exists: true }
    options[:algorithm] = :concurrently if connection.adapter_name == "PostgreSQL"
    add_index :page_views, [:shop_id, :path, :ip_hash, :created_at], **options, name: "idx_page_views_shop_daily_identity"
    add_index :page_views, [:created_at, :shop_id], **options, name: "idx_page_views_recent_shop", where: "is_bot = FALSE OR is_bot IS NULL"
  end
end
