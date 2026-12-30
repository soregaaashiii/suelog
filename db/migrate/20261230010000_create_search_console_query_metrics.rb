class CreateSearchConsoleQueryMetrics < ActiveRecord::Migration[8.1]
  def change
    create_table :search_console_query_metrics do |t|
      t.references :search_console_import, null: false, foreign_key: true
      t.integer :period, null: false
      t.string :query, limit: 2000, null: false
      t.string :path, limit: 512
      t.bigint :clicks, null: false
      t.bigint :impressions, null: false
      t.decimal :position, precision: 12, scale: 4
      t.timestamps
    end
    add_index :search_console_query_metrics, [:search_console_import_id, :period], name: "idx_gsc_queries_report_period"
  end
end
