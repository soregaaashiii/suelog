require "test_helper"

class HotpepperApiBatchesTest < ActionDispatch::IntegrationTest
  setup do
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
    @old_key = ENV["HOTPEPPER_API_KEY"]
    ENV["HOTPEPPER_API_KEY"] = "test-only"
    @shop = Shop.create!(name: "APIカフェ 北店", address: "大阪府大阪市北区梅田1-2-3 第1ビル2F", genre: "居酒屋", approved: true, last_confirmed_on: Date.current)
  end
  teardown { ENV["HOTPEPPER_API_KEY"] = @old_key }

  def records
    [{ "id" => "J003451218", "name" => @shop.name, "address" => @shop.address, "urls" => { "pc" => "https://www.hotpepper.jp/strJ003451218/" } }]
  end

  def collect(entries = records)
    post admin_hotpepper_api_batches_path, headers: @headers, params: { area_filter: "大阪市北区", trial_mode: "1" }
    assert_response :see_other
    batch = HotpepperApiBatch.order(:id).last
    execution = batch.executions.sole
    factory = ->(_shop) { Struct.new(:records_for_matching).new(entries) }
    HotpepperApi::Importer.new(batch, execution, execution.run_token, client_factory: factory).call
    assert_equal "ready", batch.reload.state
    batch
  end

  def register(batch)
    target = batch.targets.find_by!(shop_id: @shop.id)
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { match_id: target.matches.first.id, decision: "register" }
    assert_response :success
    assert JSON.parse(response.body)["success"]
    target.reload
  end

  test "registration query budget preserves locking and avoids loading import text for confirmation" do
    batch = collect
    HotpepperApiWriteLock.create_or_find_by!(name: "registration")
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] unless args.last[:cached] }, "sql.active_record") do
      register(batch)
    end
    assert_operator queries.size, :<=, 60
    assert_equal 0, queries.count { |sql| sql.match?(/INSERT INTO "hotpepper_api_write_locks"/) }
    assert queries.any? { |sql| sql.include?('"shops"."hotpepper_url"') && !sql.include?('"shops".*') }
    assert_equal "https://www.hotpepper.jp/strJ003451218/", @shop.reload.hotpepper_url
  end

  test "locked registration still rejects a shop unpublished after confirmation" do
    batch = collect
    target = batch.targets.find_by!(shop_id: @shop.id)
    match = target.matches.first
    HotpepperApi::TargetReview.call(target, "confirm", match: match)
    @shop.update_columns(on_hold: true)
    execution = batch.executions.create!(kind: "apply", selection: [match.id], run_token: SecureRandom.uuid, heartbeat_at: Time.current)
    HotpepperApiJob.perform_now(execution.id, execution.run_token)
    assert_equal "conflict", match.reload.state
    assert_nil @shop.reload.hotpepper_url
    assert_equal "completed", execution.reload.state
  end

  test "entry has search start and results reuse Enter registration UI" do
    batch = collect
    assert_nil @shop.reload.hotpepper_url
    assert_nil @shop.gurunavi_url
    get admin_hotpepper_api_batches_path, headers: @headers
    assert_response :success
    assert_select "form[action='#{admin_hotpepper_api_batches_path}']"
    assert_select "a[href='#{admin_hotpepper_api_batch_path(batch)}']", text: "照合・登録を続ける"
    get admin_hotpepper_api_batch_path(batch), headers: @headers
    assert_response :success
    assert_select "[data-controller='csv-registration']"
    assert_select "button[data-action='click->csv-registration#registerFirst']"
    assert_select "[data-csv-confidence-summary]"
    assert_select "section[data-target-shop='#{@shop.id}']"
    assert_includes response.body, "Powered by"
  end

  test "register removes from work list and undo returns it without changing other providers" do
    batch = collect
    target = register(batch)
    assert_equal "applied", target.state
    assert_equal "https://www.hotpepper.jp/strJ003451218/", @shop.reload.hotpepper_url
    assert_includes @shop.hotpepper_affiliate_url, "valuecommerce.com"
    assert_nil @shop.gurunavi_url
    get admin_hotpepper_api_batch_path(batch), headers: @headers
    assert_select "section[data-target-shop='#{@shop.id}']", count: 0
    get admin_hotpepper_api_batch_path(batch, classification: "registered"), headers: @headers
    assert_select "section[data-target-shop='#{@shop.id}']", count: 1
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { match_id: target.matches.first.id, decision: "undo" }
    assert_response :success
    assert_nil @shop.reload.hotpepper_url
    assert_equal "rolled_back", target.reload.state
  end

  test "exclude all candidates moves store to excluded and restore returns it" do
    batch = collect
    target = batch.targets.find_by!(shop_id: @shop.id)
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { decision: "exclude" }
    assert_response :success
    assert_equal "excluded", target.reload.state
    assert target.excluded_at.present?
    assert target.matches.all? { |match| match.state == "excluded" }
    assert_not HotpepperApiTarget.unregistered.exists?(target.id)
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { decision: "restore" }
    assert_response :success
    assert HotpepperApiTarget.unregistered.exists?(target.id)
    assert_nil target.reload.excluded_at
  end

  test "post scan edits are rejected before URL registration" do
    batch = collect
    @shop.update!(name: "変更された店名")
    target = batch.targets.find_by!(shop_id: @shop.id)
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { match_id: target.matches.first.id, decision: "register" }
    assert_response :unprocessable_entity
    assert_nil @shop.reload.hotpepper_url
    get admin_hotpepper_api_batch_path(batch), headers: @headers
    assert_select "button[value='refresh']", text: "現在データで再確認"
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id), headers: @headers, params: { match_id: target.matches.first.id, decision: "refresh" }
    assert_response :see_other
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { match_id: target.matches.first.id, decision: "register" }
    assert_response :success
    assert @shop.reload.hotpepper_url.present?
  end

  test "empty results stay unconfirmed and completed targets are not refetched on resume" do
    batch = collect([])
    target = batch.targets.find_by!(shop_id: @shop.id)
    assert_equal "unmatched", target.classification
    assert_nil @shop.reload.hotpepper_url
    execution = batch.executions.sole
    execution.update!(state: "queued")
    factory = ->(_shop) { raise "must not fetch completed targets" }
    HotpepperApi::Importer.new(batch, execution, execution.run_token, client_factory: factory).call
    assert_equal "ready", batch.reload.state
  end

  test "missing key does not create a batch" do
    ENV.delete("HOTPEPPER_API_KEY")
    assert_no_difference("HotpepperApiBatch.count") { post admin_hotpepper_api_batches_path, headers: @headers }
    assert_response :see_other
  end

  test "other-store URL conflicts leave work list" do
    batch = collect
    Shop.create!(name: "他店舗", address: "大阪府大阪市北区梅田8-9-1", genre: "居酒屋", approved: true, last_confirmed_on: Date.current, hotpepper_url: records.first.dig("urls", "pc"))
    target = batch.targets.find_by!(shop_id: @shop.id)
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { match_id: target.matches.first.id, decision: "register" }
    assert_response :unprocessable_entity
    assert JSON.parse(response.body)["remove_from_list"]
    assert_equal "url_conflict", target.reload.state
    assert_nil @shop.reload.hotpepper_url
  end
  test "processing result screen works before API returns" do
    post admin_hotpepper_api_batches_path, headers: @headers, params: { trial_mode: "1" }
    batch = HotpepperApiBatch.order(:id).last
    batch.targets.create!(shop_id: @shop.id, shop_snapshot: HotpepperApi::Snapshot.call(@shop))
    get admin_hotpepper_api_batch_path(batch), headers: @headers
    assert_response :success
    assert_select "section[data-target-shop='#{@shop.id}']"
    assert_select "button[value='register']", count: 0
    assert_no_difference("HotpepperApiBatch.count") { post admin_hotpepper_api_batches_path, headers: @headers }
  end

  test "later edits are preserved when undo conflicts" do
    batch = collect
    target = register(batch)
    @shop.update!(name: "登録後の編集")
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { match_id: target.matches.first.id, decision: "undo" }
    assert_response :unprocessable_entity
    assert_equal "rollback_conflict", target.reload.state
    assert_equal "登録後の編集", @shop.reload.name
    assert @shop.hotpepper_url.present?
  end

  test "API wait releases database connection lease outside a transaction" do
    batch = collect([])
    execution = batch.executions.sole
    importer = HotpepperApi::Importer.new(batch, execution, execution.run_token)
    fake_pool = Struct.new(:transaction_open, :released) do
      def active_connection? = Struct.new(:transaction_open?).new(transaction_open)
      def release_connection = self.released = true
    end
    pool = fake_pool.new(false, false)
    importer.release_connection(pool: pool)
    assert pool.released
    pool = fake_pool.new(true, false)
    importer.release_connection(pool: pool)
    assert_not pool.released, "caller transaction must stay pinned"
  end

  test "active scan can safely restart with a new token while retaining completed stores" do
    batch = collect([])
    execution = batch.executions.sole
    old_token = execution.run_token
    execution.update!(state: "running")
    post resume_admin_hotpepper_api_batch_path(batch, execution_id: execution.id), headers: @headers
    assert_response :see_other
    assert_not_equal old_token, execution.reload.run_token
    assert_equal "queued", execution.state
    assert_equal 1, batch.targets.where(shop_id: @shop.id).count
    assert_equal "unmatched", batch.targets.find_by!(shop_id: @shop.id).classification
    assert_raises(HotpepperApi::Importer::Superseded) do
      HotpepperApi::Importer.new(batch, execution, old_token).checkpoint { flunk "old scan must not write" }
    end
  end

  test "excluded list orders by exclusion time instead of views or confidence" do
    batch = collect
    target = batch.targets.find_by!(shop_id: @shop.id)
    target.update!(state: "excluded", confidence: 400, excluded_at: 2.hours.ago)
    other = Shop.create!(name: "アクセスの多い除外店", address: "大阪府大阪市北区梅田7-8-9", genre: "居酒屋", approved: true, last_confirmed_on: Date.current)
    batch.targets.create!(shop_id: other.id, shop_snapshot: HotpepperApi::Snapshot.call(other), classification: "unmatched", state: "excluded", confidence: 0, excluded_at: Time.current)
    3.times { PageView.create!(shop: other, path: "/shops/#{other.id}", is_bot: false) }
    10.times { PageView.create!(shop: @shop, path: "/shops/#{@shop.id}", is_bot: false) }
    get admin_hotpepper_api_batch_path(batch, classification: "excluded"), headers: @headers
    assert_response :success
    assert_select "section[data-target-shop]" do |cards|
      assert_equal [other.id.to_s, @shop.id.to_s], cards.map { |card| card["data-target-shop"] }
    end
  end

  test "registered stores order by latest applied time instead of confidence or access" do
    batch = collect
    older = batch.targets.find_by!(shop_id: @shop.id)
    older.update!(state: "applied", confidence: 400)
    older.matches.first.update!(state: "applied", applied_at: 1.hour.ago)
    5.times { PageView.create!(shop: @shop, path: "/shops/#{@shop.id}", is_bot: false) }
    other = Shop.create!(name: "最近登録した店", address: "大阪府大阪市北区梅田7-8-9", genre: "居酒屋", approved: true, last_confirmed_on: Date.current)
    recent = batch.targets.create!(shop_id: other.id, shop_snapshot: HotpepperApi::Snapshot.call(other), classification: "review", state: "applied", confidence: 50)
    recent.matches.create!(shop_id: other.id, hotpepper_api_row: batch.rows.first, classification: "review", state: "applied", applied_at: Time.current)
    get admin_hotpepper_api_batch_path(batch, classification: "registered"), headers: @headers
    assert_response :success
    assert_select "section[data-target-shop]" do |cards|
      assert_equal [other.id.to_s, @shop.id.to_s], cards.map { |card| card["data-target-shop"] }
    end
  end

  test "hold moves the whole store out of work and restore returns it" do
    batch = collect
    target = batch.targets.find_by!(shop_id: @shop.id)
    get admin_hotpepper_api_batch_path(batch), headers: @headers
    assert_select "section[data-target-shop='#{@shop.id}'] button[name='decision'][value='hold']"
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { decision: "hold" }
    assert_response :success
    assert_equal "held", target.reload.state
    assert_not HotpepperApiTarget.unregistered.exists?(target.id)
    assert_nil @shop.reload.hotpepper_url
    get admin_hotpepper_api_batch_path(batch), headers: @headers
    assert_select "section[data-target-shop='#{@shop.id}']", count: 0
    get admin_hotpepper_api_batch_path(batch, classification: "held"), headers: @headers
    assert_response :success
    assert_select "section[data-target-shop='#{@shop.id}'] button[value='restore']"
    assert_select "button[value='register']", count: 0
    post review_target_admin_hotpepper_api_batch_path(batch, target_id: target.id, format: :json), headers: @headers, params: { decision: "restore" }
    assert_response :success
    assert HotpepperApiTarget.unregistered.exists?(target.id)
  end

  test "new exact single-lot API matches are directly classified for bulk registration" do
    @shop.update!(address: "大阪府大阪市北区中崎町11")
    batch = collect
    target = batch.targets.find_by!(shop_id: @shop.id)
    assert_equal "bulk", target.classification
    assert_equal "bulk", target.matches.sole.classification
    assert_equal 400, target.confidence
  end

end
