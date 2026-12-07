class AddApprovedShopConfirmationIndex < ActiveRecord::Migration[7.1]
  def change
    add_index :shops, [:last_confirmed_on, :id], where: "approved = TRUE AND on_hold = FALSE", name: "idx_shops_approved_confirmation"
  end
end
