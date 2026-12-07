class AddAdminAggregateCoveringIndexes < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  def change
    options = { if_not_exists: true }
    options[:algorithm] = :concurrently if connection.adapter_name == "PostgreSQL"
    # Unlike the existing human-only index, analytics includes every view.
    add_index :page_views, :created_at, name: "idx_page_views_admin_date", **options
    add_index :shop_clicks, [:shop_id, :kind, :article_id, :id], name: "idx_shop_clicks_admin_page", **options
  end
end
