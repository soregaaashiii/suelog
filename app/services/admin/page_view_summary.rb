module Admin
  class PageViewSummary
    def call
      # Reuse the same grouped scan for the exact total and the top 50 shops.
      # Include views without an existing shop in the overall total as before.
      rows = PageView.connection.select_all(<<~SQL)
        WITH counts AS (
          SELECT shop_id, COUNT(*) AS views FROM page_views GROUP BY shop_id
        ), totals AS (
          SELECT COALESCE(SUM(views), 0) AS total_views FROM counts
        ), rankings AS (
          SELECT shops.id, shops.name, counts.views FROM counts
          INNER JOIN shops ON shops.id = counts.shop_id
          ORDER BY counts.views DESC LIMIT 50
        )
        SELECT totals.total_views, rankings.id, rankings.name, rankings.views
        FROM totals LEFT JOIN rankings ON 1 = 1 ORDER BY rankings.views DESC
      SQL
      { total: rows.first.fetch("total_views").to_i,
        shops: rows.filter_map { |row| Shop.instantiate(row.except("total_views")) if row["id"] } }
    end
  end
end
