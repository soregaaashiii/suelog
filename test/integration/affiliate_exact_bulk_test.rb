require "test_helper"

class AffiliateExactBulkTest < ActionDispatch::IntegrationTest
  setup do
    credentials = Rails.root.join("app/controllers/admin/base_controller.rb").read.match(/name: "([^"]+)", password: "([^"]+)"/)
    @headers = { "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(credentials[1], credentials[2]) }
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
  end

  [["hotpepper_api", "HotpepperApi", "hotpepper", "https://www.hotpepper.jp/strJ003451218/"],
   ["gurunavi_csv", "GurunaviCsv", "gurunavi", "https://r.gnavi.co.jp/exactlot/"]].each do |prefix, namespace, provider, url|
    test "#{provider} saved exact single-lot reviews can be bulk registered once" do
      batch, target, match, shop = candidate(prefix, namespace, url)
      get public_send("admin_#{prefix}_batch_path", batch), headers: @headers
      assert_response :success
      assert_select "[data-csv-registration-ready]", text: /登録可能 1店舗/
      assert_select "input[name='match_ids[]'][value='#{match.id}']"
      # Showing eligibility does not mutate the saved decision or the shop URL.
      assert_equal "review", match.reload.classification
      assert_nil shop.reload.public_send("#{provider}_url")
      post public_send("apply_admin_#{prefix}_batch_path", batch), headers: @headers, params: { reviewed: "1", mode: "all_ready" }
      assert_response :see_other
      execution = batch.executions.order(:id).last
      assert_equal [match.id], execution.selection
      "#{namespace}Job".constantize.perform_now(execution.id, execution.run_token)
      assert_equal "applied", match.reload.state
      assert_equal "applied", target.reload.state
      assert_equal url, shop.reload.public_send("#{provider}_url")
      assert_no_difference -> { batch.executions.count } do
        post public_send("apply_admin_#{prefix}_batch_path", batch), headers: @headers, params: { reviewed: "1", mode: "all_ready" }
      end
    end

    test "#{provider} exact review still excludes holds changed snapshots and competing URLs" do
      batch, target, match, shop = candidate(prefix, namespace, url)
      assert_equal [match.id], AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
      %w[held excluded applied url_conflict].each do |state|
        target.update!(state:)
        assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:), state
      end
      target.update!(state: "pending")
      shop.update!(address: "大阪府阪南市鳥取中12")
      assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
      shop.update!(address: "大阪府阪南市鳥取中11")
      competitor = Shop.create!(name: "別店舗", address: "大阪府阪南市鳥取中22", genre: "居酒屋", approved: true,
        last_confirmed_on: Date.current, "#{provider}_url" => url)
      assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
      competitor.destroy!
      Shop.create!(name: shop.name, address: shop.address, genre: "居酒屋", approved: true, last_confirmed_on: Date.current)
      assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
    end

    test "#{provider} duplicate source identity and multiple candidates remain excluded from bulk" do
      batch, target, match, shop = candidate(prefix, namespace, url)
      normalizer = "#{namespace}::Normalizer".constantize
      other_url = provider == "hotpepper" ? "https://www.hotpepper.jp/strJ003451219/" : "https://r.gnavi.co.jp/otherlot/"
      duplicate = batch.rows.create!(line_number: 2, csv_name: shop.name, csv_address: shop.address,
        csv_url: other_url, canonical_url: other_url, normalized_name: normalizer.name(shop.name), normalized_address: normalizer.address(shop.address))
      assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
      target.matches.create!("#{prefix}_row_id" => duplicate.id, shop_id: shop.id, classification: "review", confidence: 400, shop_snapshot: match.shop_snapshot)
      assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
    end

    test "#{provider} exact eligibility uses bounded queries for many candidates" do
      batch, _, first, _ = candidate(prefix, namespace, url)
      expected = [first.id]
      20.times do |i|
        next_url = provider == "hotpepper" ? "https://www.hotpepper.jp/strJ#{i.to_s.rjust(9, '0')}/" : "https://r.gnavi.co.jp/lot#{i}/"
        _, _, match, _ = candidate(prefix, namespace, next_url, batch: batch, suffix: i.to_s, address: "大阪府阪南市鳥取中#{100 + i}")
        expected << match.id
      end
      queries = []
      ids = nil
      ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] if args.last[:sql].start_with?("SELECT") }, "sql.active_record") do
        ids = AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
      end
      assert_equal expected.sort, ids.sort
      assert_operator queries.size, :<=, 11
      loaded = 0
      selected = nil
      ActiveSupport::Notifications.subscribed(->(*args) { payload = args.last; loaded += payload[:record_count] if payload[:class_name] == "#{namespace}Match" }, "instantiation.active_record") do
        selected = AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix: prefix, match_ids: [first.id])
      end
      assert_equal [first.id], selected
      assert_equal 1, loaded
      assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix: prefix, match_ids: [])
    end

    test "#{provider} stale unregistered row is removed without a second registration" do
      batch, target, match, shop = candidate(prefix, namespace, url)
      path = public_send("review_target_admin_#{prefix}_batch_path", batch, target_id: target.id, format: :json)
      get public_send("admin_#{prefix}_batch_path", batch), headers: @headers
      assert_select "button[name='decision'][value='register']", count: 1
      post path, headers: @headers, params: { match_id: match.id, decision: "register" }
      assert_response :success
      assert_equal "applied", match.reload.state
      registered_values = shop.reload.attributes.slice("#{provider}_url", "#{provider}_affiliate_url", "updated_at")
      assert_no_difference -> { batch.executions.count } do
        assert_no_difference -> { batch.events.count } do
          post path, headers: @headers, params: { match_id: match.id, decision: "register" }
        end
      end
      assert_response :success
      assert_equal true, response.parsed_body["remove_from_list"]
      assert_equal "registered", response.parsed_body["destination"]
      assert_equal registered_values, shop.reload.attributes.slice("#{provider}_url", "#{provider}_affiliate_url", "updated_at")
      assert_equal "applied", match.reload.state
      get public_send("admin_#{prefix}_batch_path", batch), headers: @headers
      assert_select "section[data-target-shop]", count: 0
    end

    test "#{provider} full textual match without a parcel is not bulk eligible" do
      batch, target, match, shop = candidate(prefix, namespace, url, address: "大阪府阪南市鳥取中")
      assert_empty AffiliateRegistration::ExactBulkCandidates.ids(batch, prefix:)
      get public_send("admin_#{prefix}_batch_path", batch), headers: @headers
      assert_response :success
      assert_select "[data-csv-registration-ready]", text: /登録可能 0店舗/
      assert_nil shop.reload.public_send("#{provider}_url")
    end
  end

  test "single parcel addresses are complete but city-only or floor-only addresses are not" do
    normalizer = GurunaviCsv::Normalizer
    ["大阪府阪南市鳥取中１１", "大阪府堺市美原区北余部79", "大阪府豊能郡能勢町下田262", "大阪府和泉市観音寺町 656 興和ビル １Ｆ"].each do |address|
      assert normalizer.complete?(address), address
    end
    ["大阪府阪南市鳥取中", "大阪府阪南市", "大阪府阪南市鳥取中ビル2F"].each do |address|
      assert_not normalizer.complete?(address), address
    end
  end

  private

  def candidate(prefix, namespace, url, address: "大阪府阪南市鳥取中11", batch: nil, suffix: "")
    normalizer, snapshotter = "#{namespace}::Normalizer".constantize, "#{namespace}::Snapshot".constantize
    shop = Shop.create!(name: "完全一致の#{prefix}店#{suffix}", address:, genre: "居酒屋", approved: true, last_confirmed_on: Date.current)
    batch ||= "#{namespace}Batch".constantize.create!(filename: "exact", sha256: "test", source_bytes: "", matching_basis: "shop", state: "ready")
    row = batch.rows.create!(line_number: batch.rows.count + 1, csv_name: shop.name, csv_address: shop.address, csv_url: url, canonical_url: url,
      normalized_name: normalizer.name(shop.name), normalized_address: normalizer.address(shop.address))
    target = batch.targets.create!(shop_id: shop.id, classification: "review", confidence: 400, shop_snapshot: snapshotter.call(shop))
    match = target.matches.create!("#{prefix}_row_id" => row.id, shop_id: shop.id, classification: "review", confidence: 400, shop_snapshot: snapshotter.call(shop))
    [batch, target, match, shop]
  end
end
