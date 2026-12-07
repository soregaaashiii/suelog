class AddAdminReadIndexes < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  def change
    add_index :shops, [:approved, :rejected, :on_hold, :created_at, :id], if_not_exists: true, **index_options, name: "idx_shops_admin_pending"
    add_index :shops, [:rejected, :created_at, :id], if_not_exists: true, **index_options, name: "idx_shops_admin_rejected"
    add_index :shops, [:smoking_unverified, :created_at, :id], if_not_exists: true, **index_options, name: "idx_shops_admin_unverified"
    add_index :shop_clicks, [:kind, :created_at, :shop_id, :article_id], if_not_exists: true, **index_options, name: "idx_shop_clicks_admin_metrics"
    add_index :shop_reports, :status, if_not_exists: true, **index_options, name: "idx_shop_reports_status"
    add_index :review_reports, :status, if_not_exists: true, **index_options, name: "idx_review_reports_status"
    add_index :shop_edit_requests, :status, if_not_exists: true, **index_options, name: "idx_shop_edit_requests_status"
    add_index :reviews, :status, if_not_exists: true, **index_options, name: "idx_reviews_status"
  end
  private

  def index_options
    connection.adapter_name == "PostgreSQL" ? { algorithm: :concurrently } : {}
  end
end
