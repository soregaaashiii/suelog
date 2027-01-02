# frozen_string_literal: true

class Admin::SeoPagesController < Admin::BaseController
  before_action :protect_seo_response

  def index
    load_inventory
  end

  def enqueue_api
    raise ArgumentError unless SearchConsoleApi::Config.ready?
    days = Integer(params[:days].presence || 56)
    SearchConsoleSyncRun.enqueue_days(property: SearchConsoleApi::Config.property, search_type: SearchConsoleApi::Config.search_type, days: days)
    redirect_to admin_seo_pages_path, status: :see_other, flash: { admin_notice: "API取得を予約しました。画面の表示中には取得しません。" }
  rescue ArgumentError
    redirect_to admin_seo_pages_path, status: :see_other, flash: { admin_notice: "API設定と取得日数（1〜90日）を確認してください。" }
  end

  def resume_api
    run = SearchConsoleSyncRun.find(params[:id])
    params[:refetch] == "1" ? run.refetch! : run.resume!
    redirect_to admin_seo_pages_path, status: :see_other, flash: { admin_notice: "取得の再開を予約しました。完了済みの集計結果は保持します。" }
  rescue ArgumentError
    redirect_to admin_seo_pages_path, status: :see_other, flash: { admin_notice: "実行中の取得は変更できません。完了済みの場合は再取得を選択してください。" }
  end

  def import_csv
    @import_values = import_attributes.to_h
    report = SearchConsoleCsvImporter.new(current_file: params.dig(:search_console_import, :current_file),
      previous_file: params.dig(:search_console_import, :previous_file),
      current_queries_file: params.dig(:search_console_import, :current_queries_file),
      previous_queries_file: params.dig(:search_console_import, :previous_queries_file), attributes: @import_values).call
    redirect_to admin_seo_pages_path(import_id: report.id), status: :see_other,
      flash: { admin_notice: "検索実績を取り込みました。対象期間 #{report.statistics.dig('current', 'matched')}ページが一致しました。" }
  rescue SearchConsoleCsvImporter::InvalidCsv => e
    @import_error = e.message
    load_inventory
    render :index, status: :unprocessable_entity
  end

  def edit
    load_editor
  end

  def update_metadata
    load_editor
    attributes = params.fetch(:seo_page_setting, ActionController::Parameters.new).permit(:title, :description, publication_review: %i[minimum_shops approved demand_evidence intent_evidence retain_intent]).to_h.symbolize_keys
    if attributes[:publication_review].is_a?(Hash)
      review = attributes[:publication_review]
      review["minimum_shops"] = "10" if review["minimum_shops"].blank? && review["retain_intent"] == "1"
      standard = review["minimum_shops"] == "10" && review["retain_intent"] != "1"
      attributes[:publication_review] = review["minimum_shops"].blank? || standard ? {} : review.slice("minimum_shops", "approved", "demand_evidence", "intent_evidence", "retain_intent")
    end
    attributes = { title: nil, description: nil } if params[:commit_action] == "reset"
    result = SeoPageMetadataEditor.new(path: @row.fetch(:path), attributes: attributes,
      expected_version: params.dig(:seo_page_setting, :version), defaults: @generated,
      change_note: params.dig(:seo_page_setting, :change_note)).call
    redirect_to admin_edit_seo_page_path(page_path: @row.fetch(:path), filters: @return_filters), status: :see_other,
      flash: { admin_notice: result.changed ? "SEO設定を保存しました。変更履歴に記録しました。" : "設定の変更はありません。" }
  rescue SeoPageMetadataEditor::Conflict
    @conflicting_values = attributes
    @edit_error = "別の画面で設定が更新されています。現在の内容を再確認して編集してください。"
    load_editor
    render :edit, status: :conflict
  rescue ActiveRecord::RecordInvalid => e
    @setting = e.record
    @change_note = params.dig(:seo_page_setting, :change_note)
    render :edit, status: :unprocessable_entity
  end

  def update_task
    load_editor
    attributes = params.fetch(:seo_page_task, ActionController::Parameters.new).permit(:status, :note, :handled_on).to_h.symbolize_keys
    changed = SeoPageTaskEditor.new(path: @row.fetch(:path), attributes: attributes,
      expected_version: params.dig(:seo_page_task, :version)).call
    redirect_to admin_edit_seo_page_path(page_path: @row.fetch(:path), filters: @return_filters), status: :see_other,
      flash: { admin_notice: changed ? "対応状況を保存しました。" : "対応状況の変更はありません。" }
  rescue SeoPageTaskEditor::Conflict
    @task_draft = attributes
    @task_error = "別の画面で対応状況が更新されています。現在の内容を確認して保存し直してください。"
    load_editor
    render :edit, status: :conflict
  rescue ActiveRecord::RecordInvalid => e
    @task = e.record
    render :edit, status: :unprocessable_entity
  end

  private

  def protect_seo_response
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    response.headers["Cache-Control"] = "no-store"
  end

  def import_attributes
    params.fetch(:search_console_import, ActionController::Parameters.new).permit(:period_start, :period_end, :previous_start, :previous_end, :search_context)
  end

  def load_editor
    path = params[:page_path].to_s
    @row = SeoPageCatalog.new.rows.find { |row| row.fetch(:path) == path }
    if !@row && LegacySeoPages.new.definition(path)
      entry = LegacySeoPages.new.definition(path)
      state = LegacySeoPages.new.decision(entry)
      @row = { path: path, url: PublicSitemap::HOST + path, label: entry[:label], count: state[:count],
        status: state[:count].zero? ? "not_found" : (state[:published] ? "index" : "noindex"), reason: state[:reason] }
    end
    raise ActiveRecord::RecordNotFound unless @row
    definition = GeographicPageMetadata.definition(@row.fetch(:path))
    @generated = GeographicPageMetadata.generated(**definition, count: @row.fetch(:count))
    @setting = SeoPageSetting.find_or_initialize_by(path: @row.fetch(:path))
    @task = SeoPageTask.find_or_initialize_by(path: @row.fetch(:path))
    @revisions = @setting.revisions.order(id: :desc).page(params[:history_page]).per(10)
    @return_filters = params.fetch(:filters, ActionController::Parameters.new).permit(:q, :kind, :status, :reason, :performance, :sort, :page, :import_id, :task_status, :comparison).to_h
    @report = @return_filters["import_id"].present? ? SearchConsoleImport.completed.find(@return_filters["import_id"]) : SearchConsoleImport.visible_reports.order(id: :desc).first
    @performance_row = SearchConsolePerformance.new(@report, paths: [ @row.fetch(:path) ]).apply([ @row ]).first if @report
    @revision_comparisons = SeoRevisionPerformance.new(report: @report, setting: @setting, performance: @performance_row&.fetch(:performance)).apply(@revisions)
  end

  def load_inventory
    @api_missing = SearchConsoleApi::Config.missing
    @api_enabled = SearchConsoleApi::Config.enabled?
    @api_runs = SearchConsoleSyncRun.order(id: :desc).limit(20).select(:id, :data_date, :kind, :state, :phase, :next_row, :attempts, :error_code, :search_console_import_id, :updated_at).to_a
    @reports = SearchConsoleImport.visible_reports.order(id: :desc).limit(20).to_a
    @report = params[:import_id].present? ? SearchConsoleImport.completed.find(params[:import_id]) : @reports.first
    @reports.unshift(@report) if @report && !@reports.include?(@report)
    @catalog = SearchConsolePageCatalog.new(report: @report)
    @query_opportunities = SearchConsoleQueryOpportunities.new(@report, catalog: @catalog).call if @report
    @query = params[:q].to_s.strip.first(100)
    @kind = SeoPageCatalog::KINDS.key?(params[:kind]) ? params[:kind] : ""
    @status = SeoPageCatalog::STATUSES.key?(params[:status]) ? params[:status] : ""
    @reason = SeoPageCatalog::REASONS.key?(params[:reason]) ? params[:reason] : ""
    @performance_filter = SearchConsolePerformance::FILTERS.key?(params[:performance]) ? params[:performance] : ""
    @task_status = SeoPageTask::STATUSES.key?(params[:task_status]) ? params[:task_status] : ""
    @comparison_filter = %w[ready not_ready].include?(params[:comparison]) ? params[:comparison] : ""
    @sort = (%w[shops_desc shops_asc url] + SearchConsolePerformance::SORTS.keys).include?(params[:sort]) ? params[:sort] : (@report ? "priority" : "shops_desc")
    page = [ params[:page].to_i, 1 ].max
    inventory = SeoAdminInventory.new(catalog: @catalog, report: @report, page: page,
      query: @query, kind: @kind, status: @status, reason: @reason,
      performance: @performance_filter, sort: @sort, task_status: @task_status, comparison: @comparison_filter)
    selected, total = inventory.call
    @candidate_counts = inventory.candidate_counts if @report
    @rows = Kaminari.paginate_array(selected, limit: 50, offset: (page - 1) * 50, total_count: total)
    @page_settings = SeoPageSetting.where(path: @rows.map { |row| row.fetch(:path) }).pluck(:path, :title, :description, :updated_at, :publication_review).to_h do |path, title, description, updated_at, review|
      [ path, { customized: title.present? || description.present?, publication_review: review.present?, updated_at: updated_at } ]
    end
    @editor_filters = { q: @query, kind: @kind, status: @status, reason: @reason, performance: @performance_filter, sort: @sort, page: @rows.current_page, task_status: @task_status, comparison: @comparison_filter, import_id: @report&.id }.compact
  end
end
