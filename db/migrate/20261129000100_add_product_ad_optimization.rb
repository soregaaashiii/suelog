class AddProductAdOptimization < ActiveRecord::Migration[8.1]
  def change
    add_column :affiliate_ads, :ad_type, :string, null: false, default: "fixed"
    add_column :affiliate_ads, :placements, :json, null: false, default: ["manual"]
    add_column :affiliate_ads, :page_types, :json, null: false, default: %w[shop listing article]
    add_column :affiliate_ads, :devices, :json, null: false, default: %w[desktop mobile]
    add_column :affiliate_ads, :priority, :integer, null: false, default: 0
    add_column :affiliate_ads, :frequency, :integer, null: false, default: 100
    add_column :affiliate_ads, :optimization_enabled, :boolean, null: false, default: true
    add_column :affiliate_ads, :optimization_settings, :json, null: false, default: {}
    add_column :affiliate_ads, :display_keywords, :text
    add_index :affiliate_ads, [:active, :ad_type, :priority]

    create_table :ad_products do |t|
      t.string :provider, null: false, default: "linkshare"
      t.string :external_id, null: false
      t.string :merchant_id, null: false
      t.string :sku
      t.string :rakuten_item_code
      t.string :name, null: false
      t.text :image_url
      t.text :affiliate_url, null: false
      t.text :item_url
      t.string :category
      t.text :keywords
      t.decimal :price, precision: 14, scale: 2
      t.string :currency, null: false, default: "JPY"
      t.decimal :review_rating, precision: 4, scale: 2
      t.integer :review_count
      t.boolean :available
      t.decimal :commission_rate, precision: 7, scale: 4
      t.string :commission_source
      t.datetime :fetched_at
      t.datetime :expires_at
      t.boolean :active, null: false, default: true
      t.timestamps
      t.index [:provider, :merchant_id, :external_id], unique: true, name: "index_ad_products_identity"
      t.index [:active, :expires_at]
      t.index [:provider, :merchant_id, :sku]
    end
    create_table :ad_candidates do |t|
      t.references :affiliate_ad, null: false, foreign_key: true
      t.references :ad_product, null: false, foreign_key: true
      t.string :state, null: false, default: "new"
      t.string :control, null: false, default: "auto"
      t.string :reason
      t.float :score
      t.float :delivery_weight, null: false, default: 1
      t.datetime :evaluated_at
      t.timestamps
      t.index [:affiliate_ad_id, :ad_product_id], unique: true
    end
    create_table :ad_exposures do |t|
      t.string :uid, null: false
      t.references :affiliate_ad, null: false, foreign_key: true
      t.references :ad_product, foreign_key: true
      t.string :page_key, null: false
      t.string :page_type, null: false
      t.string :category_key, null: false
      t.string :placement, null: false
      t.string :device, null: false
      t.string :identity_hash, null: false
      t.boolean :eligible, null: false, default: true
      t.datetime :displayed_at
      t.datetime :viewed_at
      t.datetime :clicked_at
      t.timestamps
      t.index :uid, unique: true
      t.index [:identity_hash, :created_at]
      t.index [:identity_hash, :clicked_at]
    end
    create_table :ad_daily_metrics do |t|
      t.references :affiliate_ad, null: false, foreign_key: true
      t.bigint :ad_product_id, null: false, default: 0
      t.date :day, null: false
      t.string :level, null: false
      t.string :context_key, null: false
      t.string :placement, null: false
      t.string :device, null: false
      t.integer :impressions, null: false, default: 0
      t.integer :viewed, null: false, default: 0
      t.integer :clicks, null: false, default: 0
      t.timestamps
      t.index [:affiliate_ad_id, :ad_product_id, :day, :level, :context_key, :placement, :device], unique: true, name: "index_ad_daily_metrics_identity"
      t.index [:affiliate_ad_id, :day, :level, :context_key], name: "index_ad_daily_metrics_context"
    end
    create_table :ad_conversions do |t|
      t.string :provider, null: false, default: "linkshare"
      t.string :external_id, null: false
      t.string :order_id, null: false
      t.string :merchant_id, null: false
      t.string :sku
      t.string :exposure_uid
      t.references :affiliate_ad, foreign_key: true
      t.references :ad_product, foreign_key: true
      t.string :page_key
      t.string :page_type
      t.string :category_key
      t.string :placement
      t.string :device
      t.string :status, null: false
      t.string :currency, null: false
      t.decimal :commission, precision: 14, scale: 2, null: false
      t.integer :quantity, null: false, default: 1
      t.datetime :occurred_at, null: false
      t.string :attribution, null: false
      t.timestamps
      t.index [:provider, :external_id], unique: true
      t.index [:affiliate_ad_id, :occurred_at]
      t.index :exposure_uid
    end
    create_table :ad_optimization_runs do |t|
      t.references :affiliate_ad, null: false, foreign_key: true
      t.string :state, null: false, default: "running"
      t.string :trigger, null: false
      t.text :message
      t.json :details, null: false, default: {}
      t.datetime :finished_at
      t.timestamps
    end
  end
end
