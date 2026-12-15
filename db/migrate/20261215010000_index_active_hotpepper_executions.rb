class IndexActiveHotpepperExecutions < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!
  def change
    options = { if_not_exists: true }
    options[:algorithm] = :concurrently if connection.adapter_name == "PostgreSQL"
    add_index :hotpepper_api_executions, :hotpepper_api_batch_id,
      where: "state IN ('queued', 'running')", name: "idx_hapi_active_executions", **options
  end
end
