# frozen_string_literal: true

# Editorial review candidates, not a claim that the prose is factually wrong.
class ArticleContentAudit
  LIMIT = 100
  def initialize(article) = @article = article

  def call
    refs = ArticlePageLinks.new.references_for(@article).fetch(:shops)
    baseline = @article.rich_text_body&.updated_at || @article.updated_at
    ids = refs.first(LIMIT)
    shops = Shop.where(id: ids).select(:id, :name, :approved, :on_hold, :updated_at, :last_confirmed_on, :smoking_unverified).index_by(&:id)
    rows = ids.filter_map do |id|
      shop = shops[id]
      reasons = []
      reasons << "店舗が削除・未登録" unless shop
      if shop
        reasons << "非公開・掲載保留" if !shop.approved? || shop.on_hold?
        reasons << "本文の最終編集後に店舗情報を更新" if baseline && shop.updated_at > baseline
        reasons << "喫煙情報が利用者未確認" if shop.smoking_unverified?
        reasons << "確認日が未登録または1年以上前" if shop.last_confirmed_on.nil? || shop.last_confirmed_on < 1.year.ago.to_date
      end
      { id: id, name: shop&.name || "店舗ID #{id}", reasons: reasons, exists: shop.present? } if reasons.any?
    end
    { rows: rows, checked: ids.size, truncated: refs.size > LIMIT, baseline: baseline }
  end
end
