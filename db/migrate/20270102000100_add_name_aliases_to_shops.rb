class AddNameAliasesToShops < ActiveRecord::Migration[8.1]
  def change
    add_column :shops, :name_aliases, :text
  end
end
