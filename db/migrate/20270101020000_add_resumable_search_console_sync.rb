class AddResumableSearchConsoleSync < ActiveRecord::Migration[8.1]
  def change
    add_column :search_console_imports, :state, :string, null: false, default: "completed"
    add_column :search_console_imports, :source_kind, :string, null: false, default: "csv"
    add_column :search_console_query_metrics, :row_key, :string, limit: 64
    add_index :search_console_query_metrics, [:search_console_import_id, :period, :row_key], unique: true, name: "idx_gsc_query_api_identity"
    create_table :search_console_sync_runs do |t|
      t.string :sync_key, limit: 64, null: false
      t.string :property, null: false
      t.string :search_type, null: false, default: "web"
      t.string :kind, null: false, default: "daily"
      t.date :data_date, null: false
      t.string :state, null: false, default: "pending"
      t.string :phase, null: false, default: "pages"
      t.integer :next_row, null: false, default: 0
      t.string :cursor, limit: 512
      t.integer :attempts, null: false, default: 0
      t.datetime :next_attempt_at
      t.datetime :lease_until
      t.string :lease_token
      t.string :error_code
      t.json :configuration, null: false, default: {}
      t.json :statistics, null: false, default: {}
      t.references :search_console_import, foreign_key: true
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end
    add_index :search_console_sync_runs, :sync_key, unique: true
    add_index :search_console_sync_runs, [:state, :next_attempt_at, :id], name: "idx_gsc_sync_ready"
  end
end
