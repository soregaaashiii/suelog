module ProductAds
  class Context
    def self.build(view, placement:, key: nil)
      shop = view.instance_variable_get(:@shop)
      article = view.instance_variable_get(:@article)
      if shop&.persisted?
        type, page, title, category = "shop", "/shops/#{shop.id}", shop.name, shop.genre.to_s
        content = [shop.genre, shop.genre_other, shop.smoking_area, shop.smoking_type].join(" ")
      elsif article&.persisted?
        type, page, title, category = "article", "/articles/#{article.slug}", article.title, "未分類"
        content = [article.summary, view.strip_tags(article.rich_text_body&.body&.to_html.to_s).first(3000)].join(" ")
      elsif view.controller_name == "maps"
        type, page, title, category = "map", view.request.path, "近くで探す", "地図"
        content = [view.params[:genre], view.params[:smoking_area], view.params[:smoking_type], view.params[:q]].join(" ")
      else
        type, page, title, category = "listing", view.request.path, view.instance_variable_get(:@page_title).to_s, "一覧"
        content = [view.instance_variable_get(:@forced_area_label), view.instance_variable_get(:@forced_genre_label), view.params[:genre], view.params[:smoking_area], view.params[:smoking_type], view.params[:q]].join(" ")
      end
      { "page_type" => type, "page_key" => page.first(255), "title" => title.to_s.first(200), "category" => category.first(120), "content" => content.first(3500), "placement" => placement, "key" => key }
    end
    def self.token(data)
      Rails.application.message_verifier("product-ad-context").generate(data, expires_in: 6.hours, purpose: "serve")
    end
    def self.decode(token)
      Rails.application.message_verifier("product-ad-context").verified(token, purpose: "serve")
    end
  end
end
