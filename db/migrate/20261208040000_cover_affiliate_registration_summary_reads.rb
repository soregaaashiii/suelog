class CoverAffiliateRegistrationSummaryReads < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  def change
    options = { if_not_exists: true }
    options[:algorithm] = :concurrently if connection.adapter_name == "PostgreSQL"
    %w[hotpepper_api gurunavi_csv].each do |prefix|
      add_index "#{prefix}_targets", ["#{prefix}_batch_id", :id, :state, :classification, :confidence], name: "idx_#{prefix}_summary_facts", **options
      add_index "#{prefix}_matches", "#{prefix}_target_id", where: "state = 'conflict'", name: "idx_#{prefix}_conflict_targets", **options
    end
  end
end
