# frozen_string_literal: true

# These public states are disjoint. The narrow UNION ALL lets PostgreSQL use
# the existing covering index instead of fetching wide shop rows for OR joins.
class PublicShopIdQuery
  def self.sql
    "#{Shop.approved.select(:id).to_sql} UNION ALL #{Shop.confirmed_non_smoking.select(:id).to_sql}"
  end

  def self.join(foreign_key)
    "INNER JOIN (#{sql}) shops ON shops.id = #{foreign_key}"
  end

  def self.batch_ids(after: nil, limit:)
    Shop.connection.select_values(batch_sql(after: after, limit: limit))
  end

  def self.batch_sql(after: nil, limit:)
    size = Integer(limit)
    raise ArgumentError, "limit must be positive" unless size.positive?
    branches = [Shop.approved, Shop.confirmed_non_smoking].each_with_index.map do |scope, index|
      scope = scope.where("shops.id > ?", Integer(after)) unless after.nil?
      bounded = scope.select(:id).reorder(id: :asc).limit(size).to_sql
      "SELECT id FROM (#{bounded}) public_ids_#{index}"
    end
    # Each disjoint branch contributes at most limit IDs to the global top
    # limit, so cap both scans before merging rather than sorting all IDs.
    "SELECT id FROM (#{branches.join(' UNION ALL ')}) public_shop_ids ORDER BY id ASC LIMIT #{size}"
  end
end
