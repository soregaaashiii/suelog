require "test_helper"

class ShopNameAliasesTest < ActiveSupport::TestCase
  setup do
    Geocoder.configure(lookup: :test)
    Geocoder::Lookup::Test.set_default_stub([])
  end
  test "registered aliases use the existing keyword index and preserve one canonical shop" do
    shop = Shop.create!(name: "テストの正式店名", genre: "カフェ", address: "大阪府吹田市", last_confirmed_on: Date.current,
      name_aliases: "旧店名\n\nよみがな\nOld Cafe\n旧店名\nテストの正式店名")
    assert_equal "旧店名\nよみがな\nOld Cafe", shop.name_aliases
    ["旧 店名", "ヨミガナ", "Ｏｌｄ　Ｃａｆｅ"].each do |query|
      assert_includes ShopKeywordSearch.apply(Shop.where(id: shop.id), query).pluck(:id), shop.id
    end
    shop.update!(name_aliases: "別名")
    assert_empty ShopKeywordSearch.apply(Shop.where(id: shop.id), "Old Cafe")
    assert_includes ShopKeywordSearch.apply(Shop.where(id: shop.id), "別名").pluck(:id), shop.id
  end

  test "aliases are bounded without generating inferred names" do
    shop = Shop.new(name_aliases: (1..21).map { |i| "別名#{i}" }.join("\n"))
    shop.valid?
    assert shop.errors[:name_aliases].any?
    shop.name_aliases = "a" * 101
    shop.valid?
    assert shop.errors[:name_aliases].any?
  end
end
