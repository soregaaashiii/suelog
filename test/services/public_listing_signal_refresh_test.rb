require "test_helper"

class PublicListingSignalRefreshTest < ActiveSupport::TestCase
  setup { ShopClick.delete_all }

  test "bounded event windows retain exact counts across sparse IDs and repeated shops" do
    now = Time.current
    shops = Shop.limit(2).pluck(:id)
    assert_equal 2, shops.size
    Shop.insert_all!([{ name: "unlisted signal shop", genre: "カフェ", approved: false, on_hold: false, created_at: now, updated_at: now }])
    other = Shop.find_by!(name: "unlisted signal shop").id
    ShopClick.insert_all!(Array.new(35) do |i|
      { id: 100_000 + i * 20_000, shop_id: i % 4 == 0 ? other : shops[i % 2], kind: "detail", created_at: now, updated_at: now }
    end)
    expected = ShopClick.where(shop_id: shops).group(:shop_id).count
    assert_equal expected, PublicListingSignals.click_counts(shops, batch_size: 7)
    assert_equal expected, PublicListingSignals.click_counts(shops)
    assert_empty PublicListingSignals.click_counts([])
  end

  test "new events after the captured ceiling belong to the next snapshot" do
    now = Time.current
    shop = Shop.first
    ShopClick.insert_all!([{ shop_id: shop.id, kind: "detail", created_at: now, updated_at: now }])
    inserted = false
    callback = ->(*args) do
      sql = args.last[:sql]
      if !inserted && sql.include?('MAX("shop_clicks"."id")')
        inserted = true
        ShopClick.insert_all!([{ shop_id: shop.id, kind: "detail", created_at: now, updated_at: now }])
      end
    end
    result = nil
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { result = PublicListingSignals.click_counts([shop.id], batch_size: 1) }
    assert inserted
    assert_equal({ shop.id => 1 }, result)
    assert_equal({ shop.id => 2 }, PublicListingSignals.click_counts([shop.id], batch_size: 1))
  end

  test "empty event history has no synthetic zero-valued products" do
    assert_empty PublicListingSignals.click_counts(Shop.limit(2).pluck(:id))
  end
end
