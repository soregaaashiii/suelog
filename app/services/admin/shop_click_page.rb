module Admin
  class ShopClickPage
    def initialize(ids)
      @ids = ids
    end

    def call
      rows = ShopClick.where(shop_id: @ids).group(:shop_id, :kind, :article_id)
        .pluck(:shop_id, :kind, :article_id, Arel.sql("COUNT(*)"), Arel.sql("MIN(id)"))
      article_ids = rows.filter_map { |_, kind, article_id, _, _| article_id if kind == "article_shop_click" }.uniq
      articles = Article.select(:id, :title, :slug).where(id: article_ids).index_by(&:id)
      counts = @ids.to_h { |id| [id, ShopClick::KINDS.to_h { |kind| [kind.to_sym, 0] }] }
      summaries = Hash.new { |hash, id| hash[id] = {} }
      rows.each do |id, kind, article_id, count, first_id|
        counts[id][kind.to_sym] += count if ShopClick::KINDS.include?(kind)
        next unless kind == "article_shop_click"
        article = articles[article_id]
        item = summaries[id][article&.id] ||= { article: article, count: 0, first_id: first_id }
        item[:count] += count
        item[:first_id] = [item[:first_id], first_id].min
      end
      counts.each_value do |values|
        total = values.values.sum
        values[:total] = total
        values[:article_flow_rate] = total.positive? ? (values[:article_shop_click].fdiv(total) * 100).round(1) : 0.0
      end
      { counts: counts, articles: summaries.transform_values { |groups| groups.values.sort_by { |row| [-row[:count], row[:first_id]] }.first(3) } }
    end
  end
end
