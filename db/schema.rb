# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2027_01_02_000200) do
  create_table "action_text_rich_texts", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ad_candidates", force: :cascade do |t|
    t.integer "ad_product_id", null: false
    t.integer "affiliate_ad_id", null: false
    t.string "control", default: "auto", null: false
    t.datetime "created_at", null: false
    t.float "delivery_weight", default: 1.0, null: false
    t.datetime "evaluated_at"
    t.string "reason"
    t.float "score"
    t.string "state", default: "new", null: false
    t.datetime "updated_at", null: false
    t.index ["ad_product_id"], name: "index_ad_candidates_on_ad_product_id"
    t.index ["affiliate_ad_id", "ad_product_id"], name: "index_ad_candidates_on_affiliate_ad_id_and_ad_product_id", unique: true
    t.index ["affiliate_ad_id"], name: "index_ad_candidates_on_affiliate_ad_id"
  end

  create_table "ad_conversions", force: :cascade do |t|
    t.integer "ad_product_id"
    t.integer "affiliate_ad_id"
    t.string "attribution", null: false
    t.string "category_key"
    t.decimal "commission", precision: 14, scale: 2, null: false
    t.datetime "created_at", null: false
    t.string "currency", null: false
    t.string "device"
    t.string "exposure_uid"
    t.string "external_id", null: false
    t.string "merchant_id", null: false
    t.datetime "occurred_at", null: false
    t.string "order_id", null: false
    t.string "page_key"
    t.string "page_type"
    t.string "placement"
    t.string "provider", default: "linkshare", null: false
    t.integer "quantity", default: 1, null: false
    t.string "sku"
    t.datetime "source_updated_at"
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["ad_product_id"], name: "index_ad_conversions_on_ad_product_id"
    t.index ["affiliate_ad_id", "occurred_at"], name: "index_ad_conversions_on_affiliate_ad_id_and_occurred_at"
    t.index ["affiliate_ad_id"], name: "index_ad_conversions_on_affiliate_ad_id"
    t.index ["exposure_uid"], name: "index_ad_conversions_on_exposure_uid"
    t.index ["provider", "external_id"], name: "index_ad_conversions_on_provider_and_external_id", unique: true
  end

  create_table "ad_daily_metrics", force: :cascade do |t|
    t.bigint "ad_product_id", default: 0, null: false
    t.integer "affiliate_ad_id", null: false
    t.integer "clicks", default: 0, null: false
    t.string "context_key", null: false
    t.datetime "created_at", null: false
    t.date "day", null: false
    t.string "device", null: false
    t.integer "impressions", default: 0, null: false
    t.string "level", null: false
    t.string "placement", null: false
    t.datetime "updated_at", null: false
    t.integer "viewed", default: 0, null: false
    t.index ["affiliate_ad_id", "ad_product_id", "day", "level", "context_key", "placement", "device"], name: "index_ad_daily_metrics_identity", unique: true
    t.index ["affiliate_ad_id", "day", "level", "context_key"], name: "index_ad_daily_metrics_context"
    t.index ["affiliate_ad_id"], name: "index_ad_daily_metrics_on_affiliate_ad_id"
  end

  create_table "ad_exposures", force: :cascade do |t|
    t.integer "ad_product_id"
    t.integer "affiliate_ad_id", null: false
    t.string "category_key", null: false
    t.datetime "clicked_at"
    t.datetime "created_at", null: false
    t.string "device", null: false
    t.datetime "displayed_at"
    t.boolean "eligible", default: true, null: false
    t.string "identity_hash", null: false
    t.string "page_key", null: false
    t.string "page_type", null: false
    t.string "placement", null: false
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.datetime "viewed_at"
    t.index ["ad_product_id"], name: "index_ad_exposures_on_ad_product_id"
    t.index ["affiliate_ad_id"], name: "index_ad_exposures_on_affiliate_ad_id"
    t.index ["identity_hash", "clicked_at"], name: "index_ad_exposures_on_identity_hash_and_clicked_at"
    t.index ["identity_hash", "created_at"], name: "index_ad_exposures_on_identity_hash_and_created_at"
    t.index ["uid"], name: "index_ad_exposures_on_uid", unique: true
  end

  create_table "ad_maintenance_leases", force: :cascade do |t|
    t.datetime "expires_at"
    t.string "key", null: false
    t.string "token"
    t.index ["key"], name: "index_ad_maintenance_leases_on_key", unique: true
  end

  create_table "ad_optimization_runs", force: :cascade do |t|
    t.integer "affiliate_ad_id", null: false
    t.datetime "created_at", null: false
    t.json "details", default: {}, null: false
    t.datetime "finished_at"
    t.text "message"
    t.string "state", default: "running", null: false
    t.string "trigger", null: false
    t.datetime "updated_at", null: false
    t.index ["affiliate_ad_id"], name: "index_ad_optimization_runs_on_affiliate_ad_id"
  end

  create_table "ad_products", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.text "affiliate_url", null: false
    t.boolean "available"
    t.string "category"
    t.decimal "commission_rate", precision: 7, scale: 4
    t.string "commission_source"
    t.datetime "created_at", null: false
    t.string "currency", default: "JPY", null: false
    t.text "description"
    t.datetime "expires_at"
    t.string "external_id", null: false
    t.datetime "fetched_at"
    t.text "image_url"
    t.text "item_url"
    t.text "keywords"
    t.string "merchant_id", null: false
    t.string "name", null: false
    t.integer "popularity_rank"
    t.decimal "price", precision: 14, scale: 2
    t.string "provider", default: "linkshare", null: false
    t.string "rakuten_item_code"
    t.integer "review_count"
    t.decimal "review_rating", precision: 4, scale: 2
    t.string "sku"
    t.datetime "updated_at", null: false
    t.index ["active", "expires_at"], name: "index_ad_products_on_active_and_expires_at"
    t.index ["provider", "merchant_id", "external_id"], name: "index_ad_products_identity", unique: true
    t.index ["provider", "merchant_id", "sku"], name: "index_ad_products_on_provider_and_merchant_id_and_sku"
  end

  create_table "affiliate_ads", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "ad_type", default: "fixed", null: false
    t.string "advertiser_name"
    t.datetime "created_at", null: false
    t.json "devices", default: ["desktop", "mobile"], null: false
    t.text "display_keywords"
    t.integer "frequency", default: 100, null: false
    t.string "image_path"
    t.string "key", null: false
    t.boolean "optimization_enabled", default: true, null: false
    t.json "optimization_settings", default: {}, null: false
    t.json "page_types", default: ["shop", "listing", "article"], null: false
    t.json "placements", default: ["manual"], null: false
    t.integer "priority", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "url", null: false
    t.index ["active", "ad_type", "priority"], name: "index_affiliate_ads_on_active_and_ad_type_and_priority"
    t.index ["key"], name: "index_affiliate_ads_on_key", unique: true
  end

  create_table "affiliate_click_events", force: :cascade do |t|
    t.bigint "ad_product_id"
    t.string "advertiser", null: false
    t.bigint "affiliate_ad_id"
    t.string "classification", null: false
    t.datetime "created_at", null: false
    t.text "destination"
    t.string "event_id", null: false
    t.string "exposure_uid"
    t.boolean "forwarded", default: false, null: false
    t.string "identity_hash", null: false
    t.string "page_path", limit: 500
    t.string "placement"
    t.text "reasons"
    t.bigint "shop_id"
    t.index ["advertiser", "created_at"], name: "index_affiliate_click_events_on_advertiser_and_created_at"
    t.index ["created_at"], name: "index_affiliate_click_events_on_created_at"
    t.index ["event_id"], name: "index_affiliate_click_events_on_event_id", unique: true
    t.index ["identity_hash", "created_at"], name: "index_affiliate_click_events_on_identity_hash_and_created_at"
  end

  create_table "area_closures", id: false, force: :cascade do |t|
    t.bigint "ancestor_id", null: false
    t.bigint "descendant_id", null: false
    t.index ["ancestor_id", "descendant_id"], name: "index_area_closures_on_ancestor_id_and_descendant_id", unique: true
    t.index ["descendant_id"], name: "index_area_closures_on_descendant_id"
  end

  create_table "area_links", force: :cascade do |t|
    t.integer "child_id", null: false
    t.boolean "navigation", default: true, null: false
    t.integer "parent_id", null: false
    t.index ["child_id"], name: "index_area_links_on_child_id"
    t.index ["parent_id", "child_id"], name: "index_area_links_on_parent_id_and_child_id", unique: true
    t.index ["parent_id"], name: "index_area_links_on_parent_id"
  end

  create_table "area_nodes", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.text "aliases"
    t.text "context"
    t.datetime "created_at", null: false
    t.string "key", null: false
    t.string "kind", null: false
    t.string "legacy_key"
    t.string "name", null: false
    t.integer "priority", default: 0, null: false
    t.text "search_text"
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_area_nodes_on_key", unique: true
    t.index ["kind", "active"], name: "index_area_nodes_on_kind_and_active"
    t.index ["legacy_key"], name: "index_area_nodes_on_legacy_key", unique: true
  end

  create_table "articles", force: :cascade do |t|
    t.text "admin_note"
    t.text "content"
    t.datetime "created_at", null: false
    t.text "meta_description"
    t.boolean "published"
    t.datetime "published_at"
    t.text "recommended_areas", default: "", null: false
    t.integer "recommended_order", default: 0, null: false
    t.string "seo_title"
    t.string "slug"
    t.text "summary"
    t.string "title"
    t.boolean "toc_enabled", default: false, null: false
    t.datetime "updated_at", null: false
    t.index ["published", "published_at", "created_at"], name: "idx_articles_public_listing"
  end

  create_table "booking_provider_settings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "hidden", default: false, null: false
    t.string "provider", null: false
    t.datetime "updated_at", null: false
    t.index ["provider"], name: "index_booking_provider_settings_on_provider", unique: true
  end

  create_table "contact_messages", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "name", null: false
    t.datetime "resolved_at"
    t.string "subject", null: false
    t.datetime "updated_at", null: false
    t.index ["resolved_at"], name: "index_contact_messages_on_resolved_at"
  end

  create_table "genre_aliases", force: :cascade do |t|
    t.integer "genre_node_id", null: false
    t.string "name", null: false
    t.string "normalized", null: false
    t.index ["genre_node_id"], name: "index_genre_aliases_on_genre_node_id"
    t.index ["normalized"], name: "index_genre_aliases_on_normalized", unique: true
  end

  create_table "genre_closures", id: false, force: :cascade do |t|
    t.bigint "ancestor_id", null: false
    t.bigint "descendant_id", null: false
    t.index ["ancestor_id", "descendant_id"], name: "index_genre_closures_on_ancestor_id_and_descendant_id", unique: true
    t.index ["descendant_id"], name: "index_genre_closures_on_descendant_id"
  end

  create_table "genre_links", force: :cascade do |t|
    t.integer "child_id", null: false
    t.integer "parent_id", null: false
    t.index ["child_id"], name: "index_genre_links_on_child_id"
    t.index ["parent_id", "child_id"], name: "index_genre_links_on_parent_id_and_child_id", unique: true
    t.index ["parent_id"], name: "index_genre_links_on_parent_id"
  end

  create_table "genre_nodes", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.boolean "category", default: false, null: false
    t.datetime "created_at", null: false
    t.string "icon"
    t.string "key", null: false
    t.string "name", null: false
    t.boolean "needs_review", default: false, null: false
    t.boolean "popular", default: false, null: false
    t.integer "priority", default: 0, null: false
    t.text "search_text"
    t.datetime "updated_at", null: false
    t.index ["active", "category"], name: "index_genre_nodes_on_active_and_category"
    t.index ["key"], name: "index_genre_nodes_on_key", unique: true
  end

  create_table "gurunavi_csv_batches", force: :cascade do |t|
    t.string "area_filter"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "matching_basis", default: "csv", null: false
    t.text "message"
    t.string "phase", default: "queued", null: false
    t.integer "processed_rows", default: 0, null: false
    t.string "sha256", null: false
    t.binary "source_bytes", null: false
    t.string "state", default: "queued", null: false
    t.integer "target_rows", default: 0, null: false
    t.integer "total_rows", default: 0, null: false
    t.boolean "trial_mode", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["sha256"], name: "index_gurunavi_csv_batches_on_sha256"
  end

  create_table "gurunavi_csv_events", force: :cascade do |t|
    t.string "action", null: false
    t.datetime "created_at", null: false
    t.integer "gurunavi_csv_batch_id", null: false
    t.bigint "gurunavi_csv_execution_id"
    t.bigint "gurunavi_csv_match_id"
    t.bigint "gurunavi_csv_row_id"
    t.text "payload"
    t.datetime "updated_at", null: false
    t.index ["gurunavi_csv_batch_id"], name: "index_gurunavi_csv_events_on_gurunavi_csv_batch_id"
  end

  create_table "gurunavi_csv_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "gurunavi_csv_batch_id", null: false
    t.datetime "heartbeat_at"
    t.string "kind", null: false
    t.text "message"
    t.integer "processed_count", default: 0, null: false
    t.string "run_token", null: false
    t.text "selection"
    t.string "state", default: "queued", null: false
    t.integer "total_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["gurunavi_csv_batch_id"], name: "index_gurunavi_csv_executions_on_gurunavi_csv_batch_id"
  end

  create_table "gurunavi_csv_matches", force: :cascade do |t|
    t.text "after_values"
    t.boolean "allow_replace", default: false, null: false
    t.datetime "applied_at"
    t.string "applied_version"
    t.text "before_values"
    t.string "classification", null: false
    t.integer "confidence", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "gurunavi_csv_row_id", null: false
    t.integer "gurunavi_csv_target_id"
    t.text "reason"
    t.datetime "rolled_back_at"
    t.bigint "shop_id", null: false
    t.text "shop_snapshot"
    t.string "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["gurunavi_csv_row_id", "shop_id"], name: "index_gcsv_match_identity", unique: true
    t.index ["gurunavi_csv_row_id"], name: "index_gurunavi_csv_matches_on_gurunavi_csv_row_id"
    t.index ["gurunavi_csv_target_id", "state"], name: "idx_gcsv_matches_target_state"
    t.index ["gurunavi_csv_target_id"], name: "idx_gurunavi_csv_conflict_targets", where: "state = 'conflict'"
    t.index ["gurunavi_csv_target_id"], name: "index_gurunavi_csv_matches_on_gurunavi_csv_target_id"
    t.index ["shop_id"], name: "index_gurunavi_csv_matches_on_shop_id"
  end

  create_table "gurunavi_csv_rows", force: :cascade do |t|
    t.text "canonical_url"
    t.string "classification", default: "pending", null: false
    t.datetime "created_at", null: false
    t.text "csv_address"
    t.string "csv_name"
    t.text "csv_url"
    t.integer "gurunavi_csv_batch_id", null: false
    t.integer "line_number", null: false
    t.string "municipality"
    t.text "normalized_address"
    t.string "normalized_name"
    t.text "raw_fields"
    t.text "raw_row"
    t.text "reason"
    t.bigint "selected_match_id"
    t.string "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["gurunavi_csv_batch_id", "canonical_url"], name: "index_gcsv_rows_url"
    t.index ["gurunavi_csv_batch_id", "classification"], name: "index_gcsv_rows_class"
    t.index ["gurunavi_csv_batch_id", "line_number"], name: "index_gcsv_rows_line", unique: true
    t.index ["gurunavi_csv_batch_id", "normalized_name", "normalized_address"], name: "index_gcsv_rows_identity"
  end

  create_table "gurunavi_csv_targets", force: :cascade do |t|
    t.string "classification", default: "pending", null: false
    t.integer "confidence", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "excluded_at"
    t.integer "gurunavi_csv_batch_id", null: false
    t.text "reason"
    t.bigint "selected_match_id"
    t.bigint "shop_id", null: false
    t.text "shop_snapshot"
    t.string "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["gurunavi_csv_batch_id", "classification"], name: "index_gcsv_target_class"
    t.index ["gurunavi_csv_batch_id", "id", "state", "classification", "confidence"], name: "idx_gurunavi_csv_summary_facts"
    t.index ["gurunavi_csv_batch_id", "shop_id"], name: "index_gcsv_target_shop", unique: true
    t.index ["gurunavi_csv_batch_id"], name: "index_gurunavi_csv_targets_on_gurunavi_csv_batch_id"
  end

  create_table "gurunavi_csv_write_locks", force: :cascade do |t|
    t.string "name", null: false
    t.index ["name"], name: "index_gurunavi_csv_write_locks_on_name", unique: true
  end

  create_table "hotpepper_api_batches", force: :cascade do |t|
    t.string "area_filter"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "matching_basis", default: "shop", null: false
    t.text "message"
    t.string "phase", default: "queued", null: false
    t.integer "processed_rows", default: 0, null: false
    t.string "sha256", null: false
    t.binary "source_bytes", null: false
    t.string "state", default: "queued", null: false
    t.integer "target_rows", default: 0, null: false
    t.integer "total_rows", default: 0, null: false
    t.boolean "trial_mode", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["sha256"], name: "index_hotpepper_api_batches_on_sha256"
  end

  create_table "hotpepper_api_events", force: :cascade do |t|
    t.string "action", null: false
    t.datetime "created_at", null: false
    t.integer "hotpepper_api_batch_id", null: false
    t.bigint "hotpepper_api_execution_id"
    t.bigint "hotpepper_api_match_id"
    t.bigint "hotpepper_api_row_id"
    t.text "payload"
    t.datetime "updated_at", null: false
    t.index ["hotpepper_api_batch_id"], name: "index_hotpepper_api_events_on_hotpepper_api_batch_id"
  end

  create_table "hotpepper_api_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "heartbeat_at"
    t.integer "hotpepper_api_batch_id", null: false
    t.string "kind", null: false
    t.text "message"
    t.integer "processed_count", default: 0, null: false
    t.string "run_token", null: false
    t.text "selection"
    t.string "state", default: "queued", null: false
    t.integer "total_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["hotpepper_api_batch_id"], name: "idx_hapi_active_executions", where: "state IN ('queued', 'running')"
    t.index ["hotpepper_api_batch_id"], name: "index_hotpepper_api_executions_on_hotpepper_api_batch_id"
  end

  create_table "hotpepper_api_matches", force: :cascade do |t|
    t.text "after_values"
    t.boolean "allow_replace", default: false, null: false
    t.datetime "applied_at"
    t.string "applied_version"
    t.text "before_values"
    t.string "classification", null: false
    t.integer "confidence", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "hotpepper_api_row_id", null: false
    t.integer "hotpepper_api_target_id"
    t.text "reason"
    t.datetime "rolled_back_at"
    t.bigint "shop_id", null: false
    t.text "shop_snapshot"
    t.string "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["hotpepper_api_row_id", "shop_id"], name: "index_hapi_match_identity", unique: true
    t.index ["hotpepper_api_row_id"], name: "index_hotpepper_api_matches_on_hotpepper_api_row_id"
    t.index ["hotpepper_api_target_id", "state"], name: "idx_hapi_matches_target_state"
    t.index ["hotpepper_api_target_id"], name: "idx_hotpepper_api_conflict_targets", where: "state = 'conflict'"
    t.index ["hotpepper_api_target_id"], name: "index_hotpepper_api_matches_on_hotpepper_api_target_id"
    t.index ["shop_id"], name: "index_hotpepper_api_matches_on_shop_id"
  end

  create_table "hotpepper_api_rows", force: :cascade do |t|
    t.text "canonical_url"
    t.string "classification", default: "pending", null: false
    t.datetime "created_at", null: false
    t.text "csv_address"
    t.string "csv_name"
    t.text "csv_url"
    t.integer "hotpepper_api_batch_id", null: false
    t.integer "line_number", null: false
    t.string "municipality"
    t.text "normalized_address"
    t.string "normalized_name"
    t.text "raw_fields"
    t.text "raw_row"
    t.text "reason"
    t.bigint "selected_match_id"
    t.string "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["hotpepper_api_batch_id", "canonical_url"], name: "index_hapi_rows_url", unique: true
    t.index ["hotpepper_api_batch_id", "classification"], name: "index_hapi_rows_class"
    t.index ["hotpepper_api_batch_id", "line_number"], name: "index_hapi_rows_line", unique: true
    t.index ["hotpepper_api_batch_id", "normalized_name", "normalized_address"], name: "index_hapi_rows_identity"
  end

  create_table "hotpepper_api_targets", force: :cascade do |t|
    t.string "classification", default: "pending", null: false
    t.integer "confidence", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "excluded_at"
    t.integer "hotpepper_api_batch_id", null: false
    t.text "reason"
    t.bigint "selected_match_id"
    t.bigint "shop_id", null: false
    t.text "shop_snapshot"
    t.string "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["hotpepper_api_batch_id", "classification"], name: "index_hapi_target_class"
    t.index ["hotpepper_api_batch_id", "id", "state", "classification", "confidence"], name: "idx_hotpepper_api_summary_facts"
    t.index ["hotpepper_api_batch_id", "shop_id"], name: "index_hapi_target_shop", unique: true
    t.index ["hotpepper_api_batch_id"], name: "index_hotpepper_api_targets_on_hotpepper_api_batch_id"
  end

  create_table "hotpepper_api_write_locks", force: :cascade do |t|
    t.string "name", null: false
    t.index ["name"], name: "index_hotpepper_api_write_locks_on_name", unique: true
  end

  create_table "page_views", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_hash"
    t.boolean "is_bot"
    t.string "path"
    t.text "referrer"
    t.integer "shop_id"
    t.datetime "updated_at", null: false
    t.text "user_agent"
    t.string "utm_campaign"
    t.string "utm_medium"
    t.string "utm_source"
    t.index ["created_at", "shop_id"], name: "idx_page_views_recent_shop", where: "is_bot = FALSE OR is_bot IS NULL"
    t.index ["created_at"], name: "idx_page_views_admin_date"
    t.index ["path", "ip_hash", "created_at"], name: "index_page_views_on_daily_identity_without_shop", where: "shop_id IS NULL"
    t.index ["shop_id", "path", "ip_hash", "created_at"], name: "idx_page_views_shop_daily_identity"
    t.index ["shop_id"], name: "idx_page_views_human_shop", where: "(is_bot = FALSE OR is_bot IS NULL) AND shop_id IS NOT NULL"
    t.index ["shop_id"], name: "index_page_views_on_shop_id"
  end

  create_table "restaurant_url_search_runs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "input_digest"
    t.text "payload"
    t.string "provider", null: false
    t.string "run_token"
    t.integer "shop_id", null: false
    t.string "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["shop_id", "provider"], name: "index_restaurant_url_search_runs_on_shop_id_and_provider", unique: true
    t.index ["shop_id"], name: "index_restaurant_url_search_runs_on_shop_id"
  end

  create_table "review_reports", force: :cascade do |t|
    t.text "comment"
    t.datetime "created_at", null: false
    t.string "reason"
    t.string "reporter_name"
    t.integer "review_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["review_id"], name: "index_review_reports_on_review_id"
    t.index ["status"], name: "idx_review_reports_status"
  end

  create_table "reviews", force: :cascade do |t|
    t.boolean "approved"
    t.string "author_name"
    t.text "comment"
    t.datetime "created_at", null: false
    t.string "edit_token"
    t.string "ip_hash"
    t.integer "rating"
    t.integer "shop_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["edit_token"], name: "index_reviews_on_edit_token", unique: true
    t.index ["shop_id"], name: "index_reviews_on_shop_id"
    t.index ["status"], name: "idx_reviews_status"
  end

  create_table "search_console_imports", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "current_filename", null: false
    t.date "period_end", null: false
    t.date "period_start", null: false
    t.date "previous_end"
    t.string "previous_filename"
    t.date "previous_start"
    t.text "search_context", null: false
    t.string "source_kind", default: "csv", null: false
    t.string "state", default: "completed", null: false
    t.json "statistics", default: {}, null: false
    t.datetime "updated_at", null: false
  end

  create_table "search_console_page_metrics", force: :cascade do |t|
    t.bigint "clicks", null: false
    t.datetime "created_at", null: false
    t.bigint "impressions", null: false
    t.string "path", limit: 512, null: false
    t.integer "period", null: false
    t.decimal "position", precision: 12, scale: 4
    t.integer "search_console_import_id", null: false
    t.datetime "updated_at", null: false
    t.index ["search_console_import_id", "period", "path"], name: "index_search_console_metrics_on_import_period_path", unique: true
    t.index ["search_console_import_id"], name: "index_search_console_page_metrics_on_search_console_import_id"
  end

  create_table "search_console_query_metrics", force: :cascade do |t|
    t.bigint "clicks", null: false
    t.datetime "created_at", null: false
    t.bigint "impressions", null: false
    t.string "path", limit: 512
    t.integer "period", null: false
    t.decimal "position", precision: 12, scale: 4
    t.string "query", limit: 2000, null: false
    t.string "row_key", limit: 64
    t.integer "search_console_import_id", null: false
    t.datetime "updated_at", null: false
    t.index ["search_console_import_id", "period", "row_key"], name: "idx_gsc_query_api_identity", unique: true
    t.index ["search_console_import_id", "period"], name: "idx_gsc_queries_report_period"
    t.index ["search_console_import_id"], name: "index_search_console_query_metrics_on_search_console_import_id"
  end

  create_table "search_console_sync_runs", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.json "configuration", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "cursor", limit: 512
    t.date "data_date", null: false
    t.string "error_code"
    t.datetime "finished_at"
    t.string "kind", default: "daily", null: false
    t.string "lease_token"
    t.datetime "lease_until"
    t.datetime "next_attempt_at"
    t.integer "next_row", default: 0, null: false
    t.string "phase", default: "pages", null: false
    t.string "property", null: false
    t.integer "search_console_import_id"
    t.string "search_type", default: "web", null: false
    t.datetime "started_at"
    t.string "state", default: "pending", null: false
    t.json "statistics", default: {}, null: false
    t.string "sync_key", limit: 64, null: false
    t.datetime "updated_at", null: false
    t.index ["search_console_import_id"], name: "index_search_console_sync_runs_on_search_console_import_id"
    t.index ["state", "next_attempt_at", "id"], name: "idx_gsc_sync_ready"
    t.index ["sync_key"], name: "index_search_console_sync_runs_on_sync_key", unique: true
  end

  create_table "seo_page_revisions", force: :cascade do |t|
    t.json "after_values", default: {}, null: false
    t.json "before_values", default: {}, null: false
    t.text "change_note"
    t.datetime "created_at", null: false
    t.integer "seo_page_setting_id", null: false
    t.datetime "updated_at", null: false
    t.index ["seo_page_setting_id", "id"], name: "index_seo_page_revisions_on_seo_page_setting_id_and_id"
    t.index ["seo_page_setting_id"], name: "index_seo_page_revisions_on_seo_page_setting_id"
  end

  create_table "seo_page_settings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "lock_version", default: 0, null: false
    t.string "path", limit: 512, null: false
    t.json "publication_review", default: {}, null: false
    t.string "title", limit: 200
    t.datetime "updated_at", null: false
    t.index ["path"], name: "index_seo_page_settings_on_path", unique: true
  end

  create_table "seo_page_tasks", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "handled_on"
    t.integer "lock_version", default: 0, null: false
    t.text "note"
    t.string "path", limit: 512, null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["path"], name: "index_seo_page_tasks_on_path", unique: true
  end

  create_table "shop_area_memberships", force: :cascade do |t|
    t.integer "area_node_id", null: false
    t.integer "shop_id", null: false
    t.string "source", default: "automatic", null: false
    t.index ["area_node_id"], name: "index_shop_area_memberships_on_area_node_id"
    t.index ["shop_id", "area_node_id"], name: "index_shop_area_memberships_on_shop_id_and_area_node_id", unique: true
    t.index ["shop_id"], name: "index_shop_area_memberships_on_shop_id"
  end

  create_table "shop_business_hour_windows", force: :cascade do |t|
    t.integer "closes_at_minute", null: false
    t.integer "opens_at_minute", null: false
    t.integer "shop_id", null: false
    t.integer "weekday", null: false
    t.index ["shop_id", "weekday", "opens_at_minute", "closes_at_minute"], name: "index_shop_hours_on_shop_day_and_range", unique: true
    t.index ["shop_id"], name: "index_shop_business_hour_windows_on_shop_id"
    t.index ["weekday", "opens_at_minute", "closes_at_minute", "shop_id"], name: "idx_shop_hours_weekday_range_shop"
    t.check_constraint "opens_at_minute >= 0 AND closes_at_minute <= 1440 AND opens_at_minute < closes_at_minute", name: "shop_hours_minute_range"
    t.check_constraint "weekday BETWEEN 0 AND 6", name: "shop_hours_weekday_range"
  end

  create_table "shop_clicks", force: :cascade do |t|
    t.integer "article_id"
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.integer "shop_id", null: false
    t.datetime "updated_at", null: false
    t.index ["article_id", "shop_id", "kind"], name: "index_shop_clicks_on_article_id_and_shop_id_and_kind"
    t.index ["article_id"], name: "index_shop_clicks_on_article_id"
    t.index ["created_at"], name: "index_shop_clicks_on_created_at"
    t.index ["kind", "created_at", "shop_id", "article_id"], name: "idx_shop_clicks_admin_metrics"
    t.index ["kind"], name: "index_shop_clicks_on_kind"
    t.index ["shop_id", "kind", "article_id", "id"], name: "idx_shop_clicks_admin_page"
    t.index ["shop_id"], name: "index_shop_clicks_on_shop_id"
  end

  create_table "shop_edit_requests", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "genre"
    t.string "genre_other"
    t.text "note"
    t.string "proposed_address"
    t.string "proposed_area"
    t.string "proposed_closed_days_text"
    t.text "proposed_holiday_hours_text"
    t.date "proposed_last_confirmed_on"
    t.string "proposed_name"
    t.string "proposed_nearest_station"
    t.text "proposed_opening_hours"
    t.json "proposed_opening_hours_json", default: {}, null: false
    t.text "proposed_opening_hours_text"
    t.string "proposed_phone"
    t.text "proposed_public_store_details"
    t.integer "proposed_smoking_area"
    t.integer "proposed_smoking_area_2"
    t.integer "proposed_smoking_type"
    t.integer "proposed_smoking_type_2"
    t.text "proposed_special_hours_note"
    t.integer "proposed_thumbnail_index"
    t.string "proposed_thumbnail_kind"
    t.string "proposer_name"
    t.integer "shop_id", null: false
    t.integer "status", default: 0, null: false
    t.text "status_report_note"
    t.string "status_report_type"
    t.datetime "updated_at", null: false
    t.index ["proposed_opening_hours_json"], name: "index_shop_edit_requests_on_proposed_opening_hours_json"
    t.index ["shop_id"], name: "index_shop_edit_requests_on_shop_id"
    t.index ["status"], name: "idx_shop_edit_requests_status"
    t.index ["status_report_type"], name: "index_shop_edit_requests_on_status_report_type"
  end

  create_table "shop_genre_memberships", force: :cascade do |t|
    t.integer "genre_node_id", null: false
    t.integer "shop_id", null: false
    t.string "source", default: "automatic", null: false
    t.index ["genre_node_id"], name: "index_shop_genre_memberships_on_genre_node_id"
    t.index ["shop_id", "genre_node_id"], name: "index_shop_genre_memberships_on_shop_id_and_genre_node_id", unique: true
    t.index ["shop_id"], name: "index_shop_genre_memberships_on_shop_id"
  end

  create_table "shop_reports", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "detail"
    t.string "reason"
    t.string "reporter_name"
    t.integer "shop_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["shop_id"], name: "index_shop_reports_on_shop_id"
    t.index ["status"], name: "idx_shop_reports_status"
  end

  create_table "shop_verification_submissions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "memo"
    t.string "result", null: false
    t.datetime "reviewed_at"
    t.bigint "reviewed_by_id"
    t.integer "shop_id", null: false
    t.string "smoking_location"
    t.string "status", default: "pending", null: false
    t.integer "sub_admin_user_id", null: false
    t.string "tobacco_type"
    t.datetime "updated_at", null: false
    t.index ["reviewed_by_id"], name: "index_shop_verification_submissions_on_reviewed_by_id"
    t.index ["shop_id"], name: "index_shop_verification_submissions_on_shop_id"
    t.index ["smoking_location"], name: "index_shop_verification_submissions_on_smoking_location"
    t.index ["status"], name: "index_shop_verification_submissions_on_status"
    t.index ["sub_admin_user_id"], name: "index_shop_verification_submissions_on_sub_admin_user_id"
    t.index ["tobacco_type"], name: "index_shop_verification_submissions_on_tobacco_type"
  end

  create_table "shops", force: :cascade do |t|
    t.string "address"
    t.integer "all_you_can_drink_type", default: 0, null: false
    t.boolean "approved", default: false, null: false
    t.string "area"
    t.integer "atmosphere"
    t.string "budget_range"
    t.string "closed_days_text"
    t.datetime "created_at", null: false
    t.string "custom_affiliate_label"
    t.string "custom_affiliate_url"
    t.string "duplicate_normalized_address"
    t.string "duplicate_normalized_name"
    t.string "genre"
    t.string "genre_other"
    t.text "gurunavi_affiliate_url"
    t.string "gurunavi_csv_identity_key"
    t.string "gurunavi_csv_url_key"
    t.text "gurunavi_url"
    t.datetime "held_at"
    t.boolean "hide_gurunavi_booking_button", default: false, null: false
    t.boolean "hide_hotpepper_booking_button", default: false, null: false
    t.boolean "hide_tabelog_booking_button", default: false, null: false
    t.text "hold_note"
    t.string "hold_reason"
    t.text "holiday_hours_text"
    t.text "hotpepper_affiliate_url"
    t.string "hotpepper_api_identity_key"
    t.string "hotpepper_api_url_key"
    t.string "hotpepper_url"
    t.json "import_metadata", default: {}, null: false
    t.string "import_source"
    t.datetime "imported_at"
    t.text "keyword_search_text"
    t.text "keyword_station_text"
    t.date "last_confirmed_on"
    t.string "last_order_text"
    t.float "latitude"
    t.float "longitude"
    t.string "name"
    t.text "name_aliases"
    t.string "nearest_station"
    t.string "normalized_phone"
    t.text "note"
    t.boolean "on_hold", default: false, null: false
    t.text "opening_hours"
    t.json "opening_hours_json"
    t.text "opening_hours_text"
    t.string "phone"
    t.boolean "phone_check_on_hold", default: false, null: false
    t.string "place_id"
    t.integer "private_room_type", default: 0, null: false
    t.text "public_store_details"
    t.text "raw_import_text"
    t.boolean "rejected"
    t.json "seat_type_tags", default: [], null: false
    t.integer "smoking_area"
    t.integer "smoking_area_2"
    t.json "smoking_condition_schedules", default: {}, null: false
    t.string "smoking_hours_text"
    t.integer "smoking_type"
    t.integer "smoking_type_2"
    t.boolean "smoking_unverified", default: false, null: false
    t.string "source"
    t.text "special_hours_note"
    t.string "tabelog_affiliate_url"
    t.string "tabelog_candidate_affiliate_url"
    t.datetime "tabelog_candidate_matched_at"
    t.string "tabelog_candidate_method"
    t.string "tabelog_candidate_url"
    t.string "tabelog_match_method"
    t.datetime "tabelog_matched_at"
    t.string "tabelog_url"
    t.integer "taste"
    t.integer "thumbnail_index"
    t.string "thumbnail_kind"
    t.datetime "updated_at", null: false
    t.index ["address"], name: "index_shops_on_address"
    t.index ["approved", "on_hold", "id", "hold_reason", "last_confirmed_on", "created_at"], name: "idx_shops_public_rank_cover"
    t.index ["approved", "rejected", "on_hold", "created_at", "id"], name: "idx_shops_admin_pending"
    t.index ["approved", "rejected"], name: "index_shops_on_approved_and_rejected"
    t.index ["created_at", "id", "duplicate_normalized_name", "duplicate_normalized_address"], name: "index_shops_on_registration_duplicate_candidates"
    t.index ["duplicate_normalized_address"], name: "index_shops_on_duplicate_normalized_address"
    t.index ["duplicate_normalized_name"], name: "index_shops_on_duplicate_normalized_name"
    t.index ["gurunavi_csv_identity_key"], name: "index_shops_on_gurunavi_csv_identity_key"
    t.index ["gurunavi_csv_url_key"], name: "index_shops_on_gurunavi_csv_url_key"
    t.index ["hold_reason"], name: "index_shops_on_hold_reason"
    t.index ["hotpepper_api_identity_key"], name: "index_shops_on_hotpepper_api_identity_key"
    t.index ["hotpepper_api_url_key"], name: "index_shops_on_hotpepper_api_url_key"
    t.index ["id"], name: "idx_shops_detailed_smoking_ids", where: "approved = TRUE AND on_hold = FALSE AND NOT (smoking_condition_schedules IS NULL OR CAST(smoking_condition_schedules AS TEXT) IN ('{}', 'null'))"
    t.index ["id"], name: "index_shops_missing_keyword_search", where: "keyword_search_text IS NULL OR keyword_station_text IS NULL"
    t.index ["last_confirmed_on", "id"], name: "idx_shops_approved_confirmation", where: "approved = TRUE AND on_hold = FALSE"
    t.index ["latitude", "longitude", "id", "genre", "genre_other", "smoking_area", "last_confirmed_on", "created_at"], name: "idx_shops_public_recommendation_cover", where: "approved = TRUE AND on_hold = FALSE AND latitude IS NOT NULL AND longitude IS NOT NULL"
    t.index ["latitude", "longitude"], name: "idx_shops_public_coordinate_bounds", where: "approved = TRUE AND on_hold = FALSE AND latitude IS NOT NULL AND longitude IS NOT NULL"
    t.index ["name", "address", "approved"], name: "index_shops_on_name_address_approved"
    t.index ["normalized_phone"], name: "index_shops_on_normalized_phone"
    t.index ["on_hold"], name: "index_shops_on_on_hold"
    t.index ["phone_check_on_hold"], name: "index_shops_on_phone_check_on_hold"
    t.index ["place_id"], name: "index_shops_on_place_id", unique: true
    t.index ["rejected", "created_at", "id"], name: "idx_shops_admin_rejected"
    t.index ["smoking_unverified", "created_at", "id"], name: "idx_shops_admin_unverified"
    t.index ["source"], name: "index_shops_on_source"
  end

  create_table "sub_admin_users", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "last_login_at"
    t.string "login_id", null: false
    t.text "memo"
    t.string "name", null: false
    t.string "password_digest", null: false
    t.json "permissions", default: [], null: false
    t.datetime "updated_at", null: false
    t.index ["login_id"], name: "index_sub_admin_users_on_login_id", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ad_candidates", "ad_products"
  add_foreign_key "ad_candidates", "affiliate_ads"
  add_foreign_key "ad_conversions", "ad_products"
  add_foreign_key "ad_conversions", "affiliate_ads"
  add_foreign_key "ad_daily_metrics", "affiliate_ads"
  add_foreign_key "ad_exposures", "ad_products"
  add_foreign_key "ad_exposures", "affiliate_ads"
  add_foreign_key "ad_optimization_runs", "affiliate_ads"
  add_foreign_key "area_links", "area_nodes", column: "child_id"
  add_foreign_key "area_links", "area_nodes", column: "parent_id"
  add_foreign_key "genre_aliases", "genre_nodes"
  add_foreign_key "genre_links", "genre_nodes", column: "child_id"
  add_foreign_key "genre_links", "genre_nodes", column: "parent_id"
  add_foreign_key "gurunavi_csv_events", "gurunavi_csv_batches"
  add_foreign_key "gurunavi_csv_executions", "gurunavi_csv_batches"
  add_foreign_key "gurunavi_csv_matches", "gurunavi_csv_rows"
  add_foreign_key "gurunavi_csv_matches", "gurunavi_csv_targets"
  add_foreign_key "gurunavi_csv_rows", "gurunavi_csv_batches"
  add_foreign_key "gurunavi_csv_targets", "gurunavi_csv_batches"
  add_foreign_key "hotpepper_api_events", "hotpepper_api_batches"
  add_foreign_key "hotpepper_api_executions", "hotpepper_api_batches"
  add_foreign_key "hotpepper_api_matches", "hotpepper_api_rows"
  add_foreign_key "hotpepper_api_matches", "hotpepper_api_targets"
  add_foreign_key "hotpepper_api_rows", "hotpepper_api_batches"
  add_foreign_key "hotpepper_api_targets", "hotpepper_api_batches"
  add_foreign_key "page_views", "shops"
  add_foreign_key "restaurant_url_search_runs", "shops"
  add_foreign_key "review_reports", "reviews"
  add_foreign_key "reviews", "shops"
  add_foreign_key "search_console_page_metrics", "search_console_imports"
  add_foreign_key "search_console_query_metrics", "search_console_imports"
  add_foreign_key "search_console_sync_runs", "search_console_imports"
  add_foreign_key "seo_page_revisions", "seo_page_settings"
  add_foreign_key "shop_area_memberships", "area_nodes"
  add_foreign_key "shop_area_memberships", "shops"
  add_foreign_key "shop_business_hour_windows", "shops"
  add_foreign_key "shop_clicks", "articles"
  add_foreign_key "shop_clicks", "shops"
  add_foreign_key "shop_edit_requests", "shops"
  add_foreign_key "shop_genre_memberships", "genre_nodes"
  add_foreign_key "shop_genre_memberships", "shops"
  add_foreign_key "shop_reports", "shops"
  add_foreign_key "shop_verification_submissions", "shops"
  add_foreign_key "shop_verification_submissions", "sub_admin_users"
end
