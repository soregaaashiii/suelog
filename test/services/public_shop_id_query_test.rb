require "test_helper"

class PublicShopIdQueryTest < ActiveSupport::TestCase
  setup { Shop.update_all(approved: false, on_hold: false) }

  test "cursor batches exactly match legacy public IDs across states reports and batch boundaries" do
    now = Time.current
    Shop.insert_all!(Array.new(1103) do |i|
      { name: "cursor #{i}", approved: i % 5 < 3, on_hold: i % 5 >= 3,
        hold_reason: i % 5 == 3 ? "was_non_smoking" : i % 5 == 4 ? "closed" : nil,
        address: "", nearest_station: "", genre: "カフェ", created_at: now, updated_at: now }
    end)
    held = Shop.where(hold_reason: "closed").first
    held.update_columns(hold_reason: "通報対応")
    ShopReport.create!(shop: held, status: :resolved, reason: "禁煙になった")
    expected = Shop.public_listing.order(:id).pluck(:id)
    actual, cursor = [], nil
    loop do
      ids = PublicShopIdQuery.batch_ids(after: cursor, limit: 500)
      break if ids.empty?
      assert_operator ids.length, :<=, 500
      assert_equal ids.sort, ids
      actual.concat(ids)
      cursor = ids.last
    end
    assert_equal expected, actual
    assert_equal actual.uniq, actual
    ShopReport.create!(shop: held, status: :resolved, reason: "閉店した")
    refute_includes PublicShopIdQuery.batch_ids(after: held.id - 1, limit: 1), held.id
  end

  test "snapshot payload reads retain legacy row contents and cursor order" do
    now = Time.current
    Shop.insert_all!(Array.new(601) do |i|
      { name: "source #{i}", approved: true, on_hold: false, address: "大阪府吹田市江坂町1-1",
        nearest_station: "江坂駅", genre: "カフェ", created_at: now, updated_at: now }
    end)
    columns = ([:id, :approved, :on_hold, :keyword_station_text] + ShopDiscoveryConditions::COLUMNS).uniq
    legacy = []
    Shop.public_listing.reorder(nil).in_batches(of: SeoSnapshotSource::BATCH_SIZE) do |batch|
      batch.pluck(*columns).each do |values|
        row = columns.zip(values).to_h
        row[:seo_genre_tokens] = ShopGenreFilter.tokens(row[:genre], row[:genre_other])
        legacy << row
      end
    end
    assert_equal legacy, SeoSnapshotSource.new.public_rows
  end
end
