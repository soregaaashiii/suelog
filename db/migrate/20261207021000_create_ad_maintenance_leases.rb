class CreateAdMaintenanceLeases < ActiveRecord::Migration[7.1]
  def change
    create_table :ad_maintenance_leases do |t|
      t.string :key, null: false
      t.string :token
      t.datetime :expires_at
      t.index :key, unique: true
    end
  end
end
