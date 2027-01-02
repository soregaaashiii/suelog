# frozen_string_literal: true

class Admin::ArticlesController < Admin::BaseController
before_action :set_article, only: [:show, :edit, :update, :destroy, :preview, :information_review]

def information_review
@audit = ArticleContentAudit.new(@article).call
end

def index
@articles = Article.select(:id, :title, :slug, :published, :published_at, :created_at).with_attached_eyecatch.order(created_at: :desc)
end

def show
end

def preview
@article_preview = true
@seo_noindex = true
@geographic_article_links = ArticlePageLinks.new.for_article(@article)
response.headers["Cache-Control"] = "private, no-store"
response.headers["X-Robots-Tag"] = "noindex, nofollow"
render "articles/show", layout: "application"
end

def new
@article = Article.new(published: false, body: "<p>[sidebar_links]</p><p><br></p>")
end

def create
@article = Article.new(article_params)
@article.defer_aicoo_activity_delivery = true

if @article.save
redirect_to admin_articles_path, notice: "記事を作成しました"
else
render :new, status: :unprocessable_entity
end
end

def edit
end

def update
@article.defer_aicoo_activity_delivery = true
if @article.update(article_params)
redirect_to admin_articles_path, notice: "記事を更新しました"
else
render :edit, status: :unprocessable_entity
end
end

def destroy
@article.defer_aicoo_activity_delivery = true
@article.destroy!
redirect_to admin_articles_path, notice: "記事を削除しました"
end

private

def set_article
scope = Article.all
scope = scope.with_rich_text_body_and_embeds.with_attached_eyecatch if %w[edit show preview].include?(action_name)
@article = scope.find_by(slug: params[:id]) || scope.find_by(id: params[:id])

raise ActiveRecord::RecordNotFound, "Article not found" unless @article
end

def article_params
params.require(:article).permit(
:title,
:slug,
:summary,
:published,
:published_at,
:admin_note,
:seo_title,
:meta_description,
:eyecatch,
:body,
:recommended_order,
recommended_area_list: []
)
end
end
