class HotpepperApiWriteLock < ApplicationRecord
  def self.registration
    find_by(name: "registration") || create_or_find_by!(name: "registration")
  end
end
