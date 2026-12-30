# frozen_string_literal: true

class SearchMasterPreparation
  def self.required(force: false)
    tasks = []
    tasks << "areas:refresh" if force || !AreaNode.exists? || !AreaClosure.exists? || !ShopAreaMembership.exists?
    tasks << "genres:refresh" if force || !GenreNode.exists? || !GenreClosure.exists? || !ShopGenreMembership.exists?
    tasks
  end
end
