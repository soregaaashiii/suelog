class Admin::AffiliateAdsController < Admin::BaseController
  before_action :set_affiliate_ad, only: [:edit, :update, :destroy, :maintain, :product, :candidate, :import_conversions]

  def index
    @affiliate_ads = AffiliateAd.order(created_at: :desc)
    since = 30.days.ago
    clicks = AffiliateClickEvent.where(created_at: since..)
    @recent_affiliate_clicks = clicks.order(id: :desc).limit(50)
    @click_counts = clicks.group(:advertiser, :classification).count
    @click_reasons = Hash.new(0)
    clicks.where.not(classification: "estimated_valid").group(:reasons).count.each do |reasons, count|
      Array(reasons).each { |reason| @click_reasons[reason] += count }
    end
    @legacy_unknown_clicks = ShopClick.where(kind: "affiliate_click").where(created_at: since..)
      .where("created_at < ?", AffiliateClickEvent.minimum(:created_at) || Time.current).count
  end

  def new
    @affiliate_ad = AffiliateAd.new(active: true)
  end

  def create
    @affiliate_ad = AffiliateAd.new(affiliate_ad_params)

    if @affiliate_ad.save
      redirect_to admin_affiliate_ads_path, notice: "広告を作成しました"
    else
      Rails.logger.debug(@affiliate_ad.errors.full_messages)
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @affiliate_ad.update(affiliate_ad_params)
      redirect_to admin_affiliate_ads_path, notice: "広告を更新しました"
    else
      Rails.logger.debug(@affiliate_ad.errors.full_messages)
      render :edit, status: :unprocessable_entity
    end
  end

  def maintain
    ProductAdMaintenanceJob.perform_later(@affiliate_ad.id) if @affiliate_ad.automated?
    redirect_to edit_admin_affiliate_ad_path(@affiliate_ad), notice: "更新を受け付けました。実行履歴で結果を確認してください"
  end

  def product
    attributes = params.require(:product).permit(:external_id, :merchant_id, :sku, :name, :image_url, :affiliate_url, :category, :keywords, :price, :review_rating, :review_count, :commission_rate, :commission_source, :available)
    product = AdProduct.find_or_initialize_by(provider: "linkshare", merchant_id: attributes[:merchant_id], external_id: attributes[:external_id])
    raise ArgumentError unless product.merchant_id == ENV["LINKSHARE_MERCHANT_ID"] && @affiliate_ad.automated?
    product.assign_attributes(attributes)
    product.currency = "JPY"
    product.fetched_at, product.expires_at = Time.current, 24.hours.from_now
    product.save!
    @affiliate_ad.ad_candidates.find_or_create_by!(ad_product: product)
    redirect_to edit_admin_affiliate_ad_path(@affiliate_ad), notice: "確認済み商品を登録しました。在庫・価格は24時間で失効します"
  rescue ActiveRecord::RecordInvalid, ArgumentError
    redirect_to edit_admin_affiliate_ad_path(@affiliate_ad), alert: "商品情報・公式リンク・承認済み広告主IDを確認してください"
  end

  def candidate
    candidate = @affiliate_ad.ad_candidates.find(params[:candidate_id])
    control = params[:control].to_s
    raise ActionController::BadRequest unless %w[auto active paused].include?(control)
    candidate.update!(control: control, state: control == "paused" ? "stopped" : "new", reason: "管理者が変更")
    redirect_to edit_admin_affiliate_ad_path(@affiliate_ad)
  end

  def import_conversions
    upload = params[:csv]
    raise ProductAds::ConversionImport::Error, "CSVを選択してください" unless upload && upload.size <= 5.megabytes
    count = ProductAds::ConversionImport.call(upload.read)
    redirect_to edit_admin_affiliate_ad_path(@affiliate_ad), notice: "#{count}件の成果を取り込みました。特定できない成果は広告に割り当てません"
  rescue ProductAds::ConversionImport::Error => e
    redirect_to edit_admin_affiliate_ad_path(@affiliate_ad), alert: e.message
  end

  def destroy
    @affiliate_ad.destroy
    redirect_to admin_affiliate_ads_path, notice: "広告を削除しました"
  end

  private

  def set_affiliate_ad
    @affiliate_ad = AffiliateAd.find(params[:id])
  end

  def affiliate_ad_params
    attributes = params.require(:affiliate_ad).permit(
      :key, :advertiser_name,
      :url,
      :image,
      :image_path,
      :active, :ad_type, :priority, :frequency, :optimization_enabled, :display_keywords,
      placements: [], page_types: [], devices: []
    )
    if params[:affiliate_ad].key?(:settings_json)
      begin
        attributes[:optimization_settings] = JSON.parse(params[:affiliate_ad][:settings_json].to_s)
      rescue JSON::ParserError
        attributes[:optimization_settings] = "invalid"
      end
    end
    attributes
  end
end