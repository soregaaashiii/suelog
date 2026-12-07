require "digest"
class Admin::GurunaviCsvBatchesController < Admin::BaseController
  before_action :load_batch, only: [ :show, :apply, :rollback, :review, :resume, :review_target, :rematch, :refresh_candidates ]
  MAX_BYTES = 25 * 1024 * 1024
  def index
    @batches = GurunaviCsvBatch.metadata.order(id: :desc).limit(50)
  end
  def new; end
  def create
    upload = params[:file]
    raise ArgumentError, "shoplist.csvを選択してください" unless upload.respond_to?(:read)
    raise ArgumentError, "CSVファイルを指定してください" unless File.extname(upload.original_filename.to_s).downcase == ".csv"
    raise ArgumentError, "CSVは25MB以下にしてください" if upload.size > MAX_BYTES
    bytes = upload.read(MAX_BYTES + 1)
    raise ArgumentError, "CSVが空か25MBを超えています" if bytes.blank? || bytes.bytesize > MAX_BYTES
    batch = GurunaviCsvBatch.create!(filename: File.basename(upload.original_filename), source_bytes: bytes.b, sha256: Digest::SHA256.hexdigest(bytes), matching_basis: "shop", trial_mode: params[:trial_mode] == "1", area_filter: params[:area_filter].to_s.strip.presence)
    execution = batch.executions.create!(kind: "match", run_token: SecureRandom.uuid, heartbeat_at: Time.current)
    batch.events.create!(action: "uploaded", payload: { filename: batch.filename, sha256: batch.sha256, trial_mode: batch.trial_mode, area_filter: batch.area_filter })
    GurunaviCsvJob.perform_later(execution.id, execution.run_token)
    redirect_to admin_gurunavi_csv_batch_path(batch), status: :see_other
  rescue ArgumentError => e
    flash.now[:admin_alert] = e.message
    render :new, status: :unprocessable_entity
  end
  def show
    return show_shop_targets if @batch.shop_first?
    @counts = @batch.rows.group(:classification).count
    @states = @batch.rows.group(:state).count
    @classification, @state, @q = params[:classification].to_s, params[:state].to_s, params[:q].to_s.strip
    @page = [ params[:page].to_i, 1 ].max
    scope = @batch.rows.order(:line_number)
    scope = @classification.present? ? scope.where(classification: @classification) : scope.where.not(classification: "out_of_scope")
    scope = scope.where(state: @state) if @state.present?
    if @q.present?
      like = "%#{ActiveRecord::Base.sanitize_sql_like(@q)}%"
      shop_ids = Shop.where("name LIKE :q OR address LIKE :q", q: like).select(:id)
      row_ids = GurunaviCsvMatch.where(shop_id: shop_ids, gurunavi_csv_row_id: @batch.rows.select(:id)).select(:gurunavi_csv_row_id)
      scope = scope.where("csv_name LIKE :q OR csv_address LIKE :q OR id IN (#{row_ids.to_sql})", q: like)
    end
    @total = scope.count
    @pages = [ (@total / 50.0).ceil, 1 ].max
    @rows = scope.offset((@page - 1) * 50).limit(50).includes(:matches).to_a
    @shops = Shop.where(id: @rows.flat_map { |r| r.matches.map(&:shop_id) }).select(:id, :name, :address, :gurunavi_url, :gurunavi_affiliate_url, :updated_at).index_by(&:id)
    @executions = @batch.executions.order(id: :desc).limit(20)
    @events = @batch.events.order(id: :desc).limit(50)
    @ready_count = ready_matches.count
    response.headers["Cache-Control"] = "no-store"
  end
  def apply
    raise GurunaviCsv::Review::Conflict, "確認チェックを入れてください" unless params[:reviewed] == "1"
    scope = ready_matches
    scope = scope.where(id: Array(params[:match_ids]).first(1000)) unless params[:mode] == "all_ready"
    enqueue("apply", scope.pluck(:id))
  rescue GurunaviCsv::Review::Conflict => e
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_alert: e.message }
  end
  def rollback
    raise GurunaviCsv::Review::Conflict, "取り消し確認チェックを入れてください" unless params[:reviewed] == "1"
    scope = batch_matches.where(state: %w[applied rollback_conflict]).where.not(applied_at: nil)
    scope = scope.where(id: Array(params[:match_ids]).first(1000)) unless params[:mode] == "all_applied"
    enqueue("rollback", scope.pluck(:id))
  rescue GurunaviCsv::Review::Conflict => e
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_alert: e.message }
  end
  def review
    row = @batch.rows.find(params[:row_id])
    match = row.matches.find(params[:match_id]) if params[:match_id].present?
    GurunaviCsv::Review.call(row, params[:decision].to_s, match: match, shop_id: params[:shop_id], allow_replace: params[:allow_replace] == "1")
    redirect_to admin_gurunavi_csv_batch_path(@batch, classification: params[:classification], q: params[:q], page: params[:page]), status: :see_other, flash: { admin_notice: "確認状態を保存しました。確定だけではURLは更新しません。" }
  rescue GurunaviCsv::Review::Conflict => e
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_alert: e.message }
  end
  def review_target
    target = @batch.targets.find(params[:target_id])
    match = target.matches.find(params[:match_id]) if params[:match_id].present?
    if params[:decision] == "register"
      raise GurunaviCsv::Review::Conflict, "候補を選択してください" unless match
      GurunaviCsv::TargetReview.call(target, "confirm", match: match, allow_replace: params[:allow_replace] == "1")
      return enqueue("apply", [ match.id ], inline: true, target: target)
    elsif params[:decision] == "undo"
      raise GurunaviCsv::Review::Conflict, "登録済みの候補を選択してください" unless match && %w[applied rollback_conflict].include?(match.state)
      return enqueue("rollback", [ match.id ], inline: true, target: target)
    end
    GurunaviCsv::TargetReview.call(target, params[:decision].to_s, match: match, line_number: params[:line_number], allow_replace: params[:allow_replace] == "1")
    message = case params[:decision]
    when "exclude" then "この店舗の候補をすべて外しました。「除外済み」から戻せます。"
    when "restore" then "未登録一覧に戻しました。"
    when "hold" then "保留中に移しました。あとで未登録に戻せます。"
    else "吸えログ店舗の確認状態を保存しました。URLはまだ更新していません。"
    end
    return render json: { success: true, message: message, shop_id: target.shop_id } if request.format.json?
    redirect_to admin_gurunavi_csv_batch_path(@batch, classification: params[:classification], q: params[:q], page: params[:page]), status: :see_other, flash: { admin_notice: message }
  rescue GurunaviCsv::Review::Conflict => e
    # A stale work-list row may already have been registered by another request.
    # Keep every write/rollback safeguard; only reconcile the visible list.
    if target && params[:decision] == "register" && GurunaviCsvTarget.registered.where(id: target.id).exists?
      message = "この店舗は既に登録済みです。未登録一覧から外しました。変更する場合は登録済み一覧の取り消しを利用してください。"
      return render json: { success: false, remove_from_list: true, destination: "registered", message: message, shop_id: target.shop_id } if request.format.json?
      return redirect_to admin_gurunavi_csv_batch_path(@batch, classification: "registered", anchor: "shop-#{target.shop_id}"), status: :see_other, flash: { admin_notice: message }
    end
    return render json: { success: false, message: e.message }, status: :unprocessable_entity if request.format.json?
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_alert: e.message }
  end
  def refresh_candidates
    execution = nil
    @batch.with_lock do
      raise GurunaviCsv::Review::Conflict, "照合完了後に実行してください" unless @batch.shop_first? && @batch.state == "ready"
      raise GurunaviCsv::Review::Conflict, "別の処理が実行中です" if @batch.executions.where(state: %w[queued running]).exists?
      execution = @batch.executions.create!(kind: params[:all_shops] == "1" ? "expand" : "confidence", total_count: @batch.targets.count, run_token: SecureRandom.uuid, heartbeat_at: Time.current)
    end
    GurunaviCsvJob.perform_later(execution.id, execution.run_token)
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_notice: "登録・除外・保留などの判断を保持し、未処理の店舗に候補を追加します。" }
  rescue GurunaviCsv::Review::Conflict => e
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_alert: e.message }
  end
  def rematch
    source = GurunaviCsvBatch.find(@batch.id)
    batch = GurunaviCsvBatch.create!(filename: source.filename, sha256: source.sha256, source_bytes: source.source_bytes, matching_basis: "shop", trial_mode: source.trial_mode, area_filter: source.area_filter)
    execution = batch.executions.create!(kind: "match", run_token: SecureRandom.uuid, heartbeat_at: Time.current)
    batch.events.create!(action: "rematched_from", payload: { source_batch_id: source.id, matching_basis: "shop" })
    GurunaviCsvJob.perform_later(execution.id, execution.run_token)
    redirect_to admin_gurunavi_csv_batch_path(batch), status: :see_other, flash: { admin_notice: "同じCSVを使い、公開中の吸えログ店舗を起点に新しく照合します。過去の確認・登録履歴は保持します。" }
  end
  def resume
    execution = @batch.executions.find(params[:execution_id])
    execution.with_lock do
      raise GurunaviCsv::Review::Conflict, "処理中または完了済みです。処理中の再開は10分後から可能です。" unless execution.restartable?
      @batch.events.create!(gurunavi_csv_execution_id: execution.id, action: "resumed", payload: { previous_state: execution.state, previous_message: execution.message })
      execution.update!(state: "queued", run_token: SecureRandom.uuid, heartbeat_at: Time.current, processed_count: 0, message: "再開待ち")
    end
    GurunaviCsvJob.perform_later(execution.id, execution.run_token)
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other
  rescue GurunaviCsv::Review::Conflict => e
    redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_alert: e.message }
  end
  private
  def show_shop_targets
    data_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @classification, @state, @q = params[:classification].to_s, "", params[:q].to_s.strip
    @page = [ params[:page].to_i, 1 ].max
    summary_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    summary = AffiliateRegistration::TargetSummary.new(@batch)
    summary_elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - summary_started_at) * 1000).round(1)
    page_elapsed = 0.0
    @counts = summary.counts
    @url_conflict_count = summary.url_conflict_count
    @unregistered_count = summary.unregistered_count
    @invalid_count = @batch.rows.where(classification: "invalid").count
    @executions = @batch.executions.order(id: :desc).limit(20)
    @events = @batch.events.order(id: :desc).limit(50)
    ready_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @ready_count = ready_matches.count
    @exact_bulk_match_ids = exact_bulk_match_ids
    ready_elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - ready_started_at) * 1000).round(1)
    @candidate_confidence_counts = summary.candidate_confidence_counts
    @remaining_confidence_counts = summary.remaining_confidence_counts
    if @classification == "invalid"
      scope = @batch.rows.where(classification: "invalid").order(:line_number)
      @total = scope.count
      @invalid_rows = scope.offset((@page - 1) * 50).limit(50)
      @targets = []
      @shops = {}
    else
      scope = case @classification
      when "registered" then @batch.targets.registered
      when "excluded" then @batch.targets.excluded
      when "held" then @batch.targets.held
      when "url_conflict" then @batch.targets.url_conflicts
      else @batch.targets.unregistered
      end
      scope = scope.where(classification: @classification) if @classification.present? && !%w[registered excluded held url_conflict].include?(@classification)
      if @q.present?
        like = "%#{ActiveRecord::Base.sanitize_sql_like(@q)}%"
        shop_ids = Shop.where("name LIKE :q OR address LIKE :q", q: like).select(:id)
        source_rows = @batch.rows.where("csv_name LIKE :q OR csv_address LIKE :q", q: like).select(:id)
        target_ids = batch_matches.where(gurunavi_csv_row_id: source_rows).select(:gurunavi_csv_target_id)
        scope = scope.where("gurunavi_csv_targets.shop_id IN (#{shop_ids.to_sql}) OR gurunavi_csv_targets.shop_snapshot LIKE :q OR gurunavi_csv_targets.id IN (#{target_ids.to_sql})", q: like)
      end
      @total = @q.present? ? scope.count : summary.total_for(@classification)
      @page = [ @page, [ (@total / 50.0).ceil, 1 ].max ].min
      page_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @targets = AffiliateRegistration::TargetPage.call(scope, prefix: "gurunavi_csv", group: @classification, page: @page)
      page_elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - page_started_at) * 1000).round(1)
      @shops = Shop.where(id: @targets.map(&:shop_id)).select(:id, :name, :address, :gurunavi_url, :gurunavi_affiliate_url, :updated_at).index_by(&:id)
    end
    @pages = [ (@total / 50.0).ceil, 1 ].max
    response.headers["Cache-Control"] = "no-store"
    data_elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - data_started_at) * 1000).round(1)
    render_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    render :show
    render_elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - render_started_at) * 1000).round(1)
    response.headers["Server-Timing"] = "affiliate_data;dur=#{data_elapsed}, affiliate_render;dur=#{render_elapsed}, affiliate_summary;dur=#{summary_elapsed}, affiliate_ready;dur=#{ready_elapsed}, affiliate_page;dur=#{page_elapsed}"
  end
  def load_batch = @batch = GurunaviCsvBatch.metadata.find(params[:id])
  def batch_matches = GurunaviCsvMatch.where(gurunavi_csv_row_id: @batch.rows.select(:id))
  def exact_bulk_match_ids
    @exact_bulk_match_ids ||= AffiliateRegistration::ExactBulkCandidates.ids(@batch, prefix: "gurunavi_csv")
  end
  def ready_matches
    if @batch.shop_first?
      standard = batch_matches.joins(:gurunavi_csv_target).where("(gurunavi_csv_matches.classification = 'bulk' AND gurunavi_csv_matches.state = 'pending' AND gurunavi_csv_targets.classification = 'bulk' AND gurunavi_csv_targets.state = 'pending') OR (gurunavi_csv_matches.state = 'confirmed' AND gurunavi_csv_targets.state = 'confirmed' AND gurunavi_csv_targets.selected_match_id = gurunavi_csv_matches.id)")
      return standard.or(batch_matches.joins(:gurunavi_csv_target).where(id: exact_bulk_match_ids))
    end
    batch_matches.joins(:gurunavi_csv_row).where("(gurunavi_csv_matches.classification = 'bulk' AND gurunavi_csv_matches.state = 'pending' AND gurunavi_csv_rows.state = 'pending') OR (gurunavi_csv_matches.state = 'confirmed' AND gurunavi_csv_rows.state = 'confirmed' AND gurunavi_csv_rows.selected_match_id = gurunavi_csv_matches.id)")
  end
  def enqueue(kind, ids, inline: false, target: nil)
    raise GurunaviCsv::Review::Conflict, "対象候補を選択してください" if ids.empty?
    execution = nil
    GurunaviCsvBatch.transaction do
      batch = GurunaviCsvBatch.metadata.lock.find(@batch.id)
      raise GurunaviCsv::Review::Conflict, "照合完了後に操作してください" unless batch.state == "ready"
      raise GurunaviCsv::Review::Conflict, "別の処理を実行中です。完了または実行履歴から再開してください。" if batch.executions.where(state: %w[queued running]).exists?
      execution = batch.executions.create!(kind: kind, selection: ids, total_count: ids.size, run_token: SecureRandom.uuid, heartbeat_at: Time.current)
      batch.events.create!(gurunavi_csv_execution_id: execution.id, action: "#{kind}_requested", payload: { selected_match_ids: ids })
    end
    if inline
      GurunaviCsvJob.perform_now(execution.id, execution.run_token)
      match = batch_matches.find(ids.sole)
      success = match.state == (kind == "apply" ? "applied" : "rolled_back") || (kind == "apply" && match.state == "skipped")
      message = success ? (kind == "apply" ? "登録しました。間違えた場合は「取り消す」で戻せます。" : "登録を取り消しました。別の候補を選んで登録できます。") : (execution.reload.message.presence if execution.state == "failed") || match.reason
      if request.format.json?
        url_conflict = target.reload.state == "url_conflict"
        return render json: { success: success, remove_from_list: url_conflict, destination: url_conflict ? "conflict" : nil, message: url_conflict ? "他店舗に登録済みのため、競合一覧へ移しました。" : message, shop_id: target.shop_id }, status: success ? :ok : :unprocessable_entity
      end
      redirect_to admin_gurunavi_csv_batch_path(@batch, classification: params[:classification], state: params[:state], q: params[:q], page: params[:page], anchor: "shop-#{target.shop_id}"), status: :see_other, flash: { (success ? :admin_notice : :admin_alert) => message }
    else
      GurunaviCsvJob.perform_later(execution.id, execution.run_token)
      redirect_to admin_gurunavi_csv_batch_path(@batch), status: :see_other, flash: { admin_notice: "#{ids.size}件の#{kind == 'apply' ? '登録' : '取り消し'}を受け付けました。" }
    end
  end
end
