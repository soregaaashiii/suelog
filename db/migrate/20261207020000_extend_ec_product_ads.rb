class ExtendEcProductAds < ActiveRecord::Migration[7.1]
  def change
    add_column :ad_products, :description, :text
    add_column :ad_products, :popularity_rank, :integer
    add_column :ad_conversions, :source_updated_at, :datetime
  end
end
