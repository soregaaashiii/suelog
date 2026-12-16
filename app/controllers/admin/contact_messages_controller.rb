class Admin::ContactMessagesController < Admin::BaseController
  before_action :set_status
  before_action :set_contact_message, only: [:show, :destroy, :resolve, :reopen]

  def index
    scope = ContactMessage.all
    @counts = { "all" => scope.count, "pending" => scope.pending.count }
    @counts["resolved"] = @counts["all"] - @counts["pending"]
    scope = scope.pending if @status == "pending"
    scope = scope.resolved if @status == "resolved"
    @contact_messages = scope.order(created_at: :desc, id: :desc)
  end

  def show
  end

  def resolve
    @contact_message.update!(resolved_at: @contact_message.resolved_at || Time.current)
    redirect_to admin_contact_messages_path(status: @status), status: :see_other,
      flash: { admin_notice: "対応済みにしました" }
  end

  def bulk_resolve
    ids = Array(params[:contact_message_ids]).map(&:to_s).select { |id| id.match?(/\A[1-9]\d*\z/) }.map(&:to_i).uniq
    if ids.empty?
      return redirect_to admin_contact_messages_path(status: @status), status: :see_other,
        flash: { admin_alert: "お問い合わせを選択してください" }
    end

    now = Time.current
    count = ContactMessage.pending.where(id: ids).update_all(resolved_at: now, updated_at: now)
    redirect_to admin_contact_messages_path(status: @status), status: :see_other,
      flash: { admin_notice: "#{count}件を対応済みにしました" }
  end

  def reopen
    @contact_message.update!(resolved_at: nil)
    redirect_to admin_contact_messages_path(status: @status), status: :see_other,
      flash: { admin_notice: "未対応に戻しました" }
  end

  def destroy
    @contact_message.destroy!
    redirect_to admin_contact_messages_path(status: @status), status: :see_other,
      flash: { admin_notice: "削除しました" }
  end

  private

  def set_status
    @status = %w[pending resolved all].include?(params[:status]) ? params[:status] : "pending"
  end

  def set_contact_message
    @contact_message = ContactMessage.find(params[:id])
  end
end
