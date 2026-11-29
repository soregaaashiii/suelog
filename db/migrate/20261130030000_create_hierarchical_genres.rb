class CreateHierarchicalGenres < ActiveRecord::Migration[8.1]
  def change
    create_table :genre_nodes do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.boolean :category, null: false, default: false
      t.string :icon
      t.integer :priority, null: false, default: 0
      t.boolean :popular, null: false, default: false
      t.boolean :active, null: false, default: true
      t.boolean :needs_review, null: false, default: false
      t.text :search_text
      t.timestamps
    end
    add_index :genre_nodes, :key, unique: true
    add_index :genre_nodes, [:active, :category]
    create_table :genre_aliases do |t|
      t.references :genre_node, null: false, foreign_key: true
      t.string :name, null: false
      t.string :normalized, null: false
    end
    add_index :genre_aliases, :normalized, unique: true
    create_table :genre_links do |t|
      t.references :parent, null: false, foreign_key: { to_table: :genre_nodes }
      t.references :child, null: false, foreign_key: { to_table: :genre_nodes }
    end
    add_index :genre_links, [:parent_id, :child_id], unique: true
    create_table :genre_closures, id: false do |t|
      t.bigint :ancestor_id, null: false
      t.bigint :descendant_id, null: false
    end
    add_index :genre_closures, [:ancestor_id, :descendant_id], unique: true
    add_index :genre_closures, :descendant_id
    create_table :shop_genre_memberships do |t|
      t.references :shop, null: false, foreign_key: true
      t.references :genre_node, null: false, foreign_key: true
      t.string :source, null: false, default: 'automatic'
    end
    add_index :shop_genre_memberships, [:shop_id, :genre_node_id], unique: true
  end
end
