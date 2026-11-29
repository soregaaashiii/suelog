class CreateAffiliateClickEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :affiliate_ads, :advertiser_name, :string
    create_table :affiliate_click_events do |t|
      t.string :advertiser, null: false
      t.bigint :shop_id
      t.bigint :affiliate_ad_id
      t.bigint :ad_product_id
      t.string :exposure_uid
      t.string :page_path, limit: 500
      t.string :placement
      t.text :destination
      t.string :identity_hash, null: false
      t.string :classification, null: false
      t.text :reasons
      t.boolean :forwarded, default: false, null: false
      t.string :event_id, null: false
      t.datetime :created_at, null: false
    end
    add_index :affiliate_click_events, :created_at
    add_index :affiliate_click_events, [:advertiser, :created_at]
    add_index :affiliate_click_events, [:identity_hash, :created_at]
    add_index :affiliate_click_events, :event_id, unique: true
  end
end
