class ArticlesController < ApplicationController
  around_action :profile_slow_article_queries, only: :show
  def index
    @q = params[:q].to_s.strip

    @articles = Article.published.select(:id, :slug, :title, :summary, :published_at, :created_at, :updated_at).with_attached_eyecatch

    if @q.present?
      @articles = @articles.left_joins(:rich_text_body).where(
        "articles.title LIKE :q OR articles.summary LIKE :q OR action_text_rich_texts.body LIKE :q",
        q: "%#{@q}%"
      )
    end
  end

  def show
    @article = Article.published.with_rich_text_body_and_embeds.with_attached_eyecatch.find_by!(slug: params[:id])
    @geographic_article_links = ArticlePageLinks.new.for_article(@article)
  end

  def profile_slow_article_queries
    samples = []
    request_thread = Thread.current
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*args|
      next unless Thread.current == request_thread
      event = ActiveSupport::Notifications::Event.new(*args)
      next if event.payload[:cached] || event.payload[:name] == "SCHEMA"
      # Query names and times only: never SQL, bind values or credentials.
      samples << [event.payload[:name], event.duration.round(1)]
    end
    yield
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    Rails.logger.info("[article_query_profile] #{ { article_id: @article&.id, total_ms: (elapsed * 1000).round, queries: samples.sort_by { |_, ms| -ms }.first(10) }.to_json }") if elapsed >= 2
  end
  private :profile_slow_article_queries

  def track_shop_click
    article = Article.published.find_by!(slug: params[:id])
    shop = Shop.approved.find(params[:shop_id])

    shop.shop_clicks.create!(
      kind: "article_shop_click",
      article: article
    )

    redirect_to shop_path(shop)
  rescue ActiveRecord::RecordNotFound
    raise
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn("[article_shop_click] validation failed: #{e.message}")
    redirect_to article_path(params[:id]), alert: "クリック記録に失敗しました"
  rescue StandardError => e
    Rails.logger.warn("[article_shop_click] #{e.class}: #{e.message}")
    redirect_to article_path(params[:id]), alert: "クリック記録に失敗しました"
  end
end
