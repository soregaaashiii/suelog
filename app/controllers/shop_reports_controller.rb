class ShopReportsController < ApplicationController
  REPORT_LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new(size: 2.megabytes)
  rate_limit to: 10, within: 10.minutes, store: REPORT_LIMIT_STORE, by: -> { AffiliateClicks::Traffic.identity(request) }, only: :create,
    with: -> { response.headers["Retry-After"] = "600"; render plain: "送信が続いています。時間をおいてから再度お試しください。", status: :too_many_requests }
  def new
    @shop = Shop.find(params[:shop_id])
    @report = ShopReport.new
  end

  def create
    @shop = Shop.find(params[:shop_id])
    return head :unprocessable_entity if params.dig(:shop_report, :website).present?
    @report = @shop.shop_reports.build(report_params)
    @report.status = :pending

    key = "report-duplicate:#{Digest::SHA256.hexdigest([ AffiliateClicks::Traffic.identity(request), @shop.id, @report.reason, @report.detail, @report.visited_on ].join('|'))}"
    reserved = REPORT_LIMIT_STORE.write(key, true, unless_exist: true, expires_in: 10.minutes)
    return redirect_to shop_path(@shop), notice: "同じ内容を受信済みです。管理者の確認をお待ちください。" unless reserved

    saved = begin
      @report.save
    rescue StandardError
      REPORT_LIMIT_STORE.delete(key)
      raise
    end
    if saved
      flash[:public_event] = "submit_smoking_report" if @report.observation?
      redirect_to shop_path(@shop), notice: "通報を送信しました（確認後に対応されます）"
    else
      REPORT_LIMIT_STORE.delete(key)
      render :new, status: :unprocessable_entity
    end
  end

  private

  def report_params
    params.require(:shop_report).permit(:reporter_name, :reason, :detail, :visited_on)
  end
end
