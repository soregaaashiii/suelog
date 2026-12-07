class AddPublicArticleListingIndex < ActiveRecord::Migration[7.1]
  def change
    add_index :articles, [:published, :published_at, :created_at], name: "idx_articles_public_listing"
  end
end
