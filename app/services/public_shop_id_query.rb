# frozen_string_literal: true

# These public states are disjoint. The narrow UNION ALL lets PostgreSQL use
# the existing covering index instead of fetching wide shop rows for OR joins.
class PublicShopIdQuery
  def self.join(foreign_key)
    ids = "#{Shop.approved.select(:id).to_sql} UNION ALL #{Shop.confirmed_non_smoking.select(:id).to_sql}"
    "INNER JOIN (#{ids}) shops ON shops.id = #{foreign_key}"
  end
end
