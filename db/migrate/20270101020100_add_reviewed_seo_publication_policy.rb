class AddReviewedSeoPublicationPolicy < ActiveRecord::Migration[8.1]
  def change
    add_column :seo_page_settings, :publication_review, :json, default: {}, null: false
  end
end
