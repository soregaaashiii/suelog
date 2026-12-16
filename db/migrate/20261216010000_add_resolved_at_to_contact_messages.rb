class AddResolvedAtToContactMessages < ActiveRecord::Migration[8.0]
  def change
    add_column :contact_messages, :resolved_at, :datetime
    add_index :contact_messages, :resolved_at
  end
end
