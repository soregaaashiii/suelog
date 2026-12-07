class ScheduledProductAdMaintenanceJob < ApplicationJob
  queue_as :default
  def perform
    ProductAds::ScheduledMaintenance.call
  end
end
