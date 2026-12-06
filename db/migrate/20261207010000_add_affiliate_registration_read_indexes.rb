class AddAffiliateRegistrationReadIndexes < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    options = { if_not_exists: true }
    options[:algorithm] = :concurrently if connection.adapter_name == "PostgreSQL"
    add_index :hotpepper_api_matches, [:hotpepper_api_target_id, :state], name: "idx_hapi_matches_target_state", **options
    add_index :gurunavi_csv_matches, [:gurunavi_csv_target_id, :state], name: "idx_gcsv_matches_target_state", **options
    add_index :page_views, :shop_id, name: "idx_page_views_human_shop",
      where: "(is_bot = FALSE OR is_bot IS NULL) AND shop_id IS NOT NULL", **options
  end

  def down
    options = { if_exists: true }
    options[:algorithm] = :concurrently if connection.adapter_name == "PostgreSQL"
    remove_index :page_views, name: "idx_page_views_human_shop", **options
    remove_index :gurunavi_csv_matches, name: "idx_gcsv_matches_target_state", **options
    remove_index :hotpepper_api_matches, name: "idx_hapi_matches_target_state", **options
  end
end
