class CreateHierarchicalAreas < ActiveRecord::Migration[8.1]
  def change
    create_table :area_nodes do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :kind, null: false
      t.text :aliases
      t.text :context
      t.text :search_text
      t.string :legacy_key
      t.boolean :active, null: false, default: true
      t.integer :priority, null: false, default: 0
      t.timestamps
    end
    add_index :area_nodes, :key, unique: true
    add_index :area_nodes, :legacy_key, unique: true
    add_index :area_nodes, [:kind, :active]
    create_table :area_links do |t|
      t.references :parent, null: false, foreign_key: { to_table: :area_nodes }
      t.references :child, null: false, foreign_key: { to_table: :area_nodes }
      t.boolean :navigation, default: true, null: false
    end
    add_index :area_links, [:parent_id, :child_id], unique: true
    create_table :area_closures, id: false do |t|
      t.bigint :ancestor_id, null: false
      t.bigint :descendant_id, null: false
    end
    add_index :area_closures, [:ancestor_id, :descendant_id], unique: true
    add_index :area_closures, :descendant_id
    create_table :shop_area_memberships do |t|
      t.references :shop, null: false, foreign_key: true
      t.references :area_node, null: false, foreign_key: true
      t.string :source, null: false, default: "automatic"
    end
    add_index :shop_area_memberships, [:shop_id, :area_node_id], unique: true
  end
end
