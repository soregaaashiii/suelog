require "test_helper"
require_relative "../../support/genre_catalog_fixture"
class GenresCatalogTest < ActiveSupport::TestCase
  include GenreCatalogFixture
  setup { setup_genre_catalog }
  teardown { Genres::Indexer.clear_cache! }
  test "all master and both raw shop fields including unpublished genres are preserved and classified" do
    shop = genre_shop("独自店", genre: "その他", genre_other: "未承認専用料理、独特な菓子", approved: false)
    before = shop.attributes.slice("genre", "genre_other")
    dry = Genres::Inventory.report
    assert dry[:dry_run]
    assert_includes dry[:genres].map { |r| r[:original] }, "未承認専用料理"
    Genres::Bootstrap.call
    Genres::Indexer.refresh!
    audit = Genres::Indexer.audit
    assert_equal 100.0, audit[:classification_rate]
    assert_empty audit[:missing]
    assert_empty audit[:missing_shop_ids]
    assert_equal before, shop.reload.attributes.slice("genre", "genre_other")
    assert genre_named("未承認専用料理").needs_review?
    assert GenreClosure.exists?(ancestor_id: category("other").id, descendant_id: genre_named("未承認専用料理").id)
    assert_equal 2, shop.shop_genre_memberships.count
  end
  test "aliases are one canonical record and multi category queries never duplicate a shop" do
    shop = genre_shop("鳥店", genre: "焼鳥", genre_other: "焼き鳥、やきとり")
    ids = %w[焼鳥 焼き鳥 やきとり].map { |name| genre_named(name).id }
    assert_equal 1, ids.uniq.size
    assert_equal 1, shop.shop_genre_memberships.count
    %w[drinks japanese meat].each { |key| assert_equal [shop.id], category(key).shop_scope.pluck(:id) }
    assert_equal 1, Genres::Catalog.counts([category("japanese").id])[category("japanese").id]
    assert_equal [ids.first], Genres::Catalog.search("やきとり").map { |r| r[:id] }
  end
  test "ramen has identical results via three parents and broad categories include descendants" do
    shop = genre_shop("麺店", genre: "ラーメン")
    ramen = genre_named("ラーメン")
    assert_equal 3, ramen.parents.count
    %w[chinese asian noodles].each do |key|
      assert_includes Genres::Catalog.children(category(key)).map { |r| r[:id] }, ramen.id
      assert_equal [shop.id], category(key).shop_scope.pluck(:id)
    end
    assert_equal [shop.id], ramen.shop_scope.pluck(:id)
  end
  test "observed optional detail is auto classified and not created ahead of evidence" do
    assert_nil GenreAlias.find_by(normalized: GenreNode.normalize("インドカレー"))
    shop = genre_shop("カレー店", genre: "その他", genre_other: "インドカレー")
    node = genre_named("インドカレー")
    assert_equal [genre_named("カレー").id], node.parents.ids
    assert_equal [shop.id], node.shop_scope.pluck(:id)
    assert_equal [shop.id], genre_named("カレー").shop_scope.pluck(:id)
    assert_equal [shop.id], category("asian").shop_scope.pluck(:id)
  end
  test "new unknown genre remains individually searchable under Other after refresh and edits" do
    shop = genre_shop("未知店", genre: "その他", genre_other: "未知の業態")
    node = genre_named("未知の業態")
    assert_equal [shop.id], node.shop_scope.pluck(:id)
    assert_equal [node.id], Genres::Catalog.search("未知の業態").map { |r| r[:id] }
    node.update!(priority: 678, active: false)
    node.parent_links.delete_all
    Genres::Graph.attach(category("casual"), node)
    Genres::Bootstrap.call
    Genres::Indexer.refresh!
    assert_equal [category("casual").id], node.parents.ids
    assert_equal 678, node.reload.priority
    refute node.active?
    assert_empty Genres::Catalog.search("未知の業態")
  end
  test "address and unrelated shop edits do not alter original genre and updates sync memberships" do
    shop = genre_shop("移行", genre: "焼肉")
    node = genre_named("焼肉")
    shop.update!(genre: "カフェ")
    assert_empty node.shop_scope.pluck(:id)
    assert_equal [shop.id], genre_named("カフェ").shop_scope.pluck(:id)
    ShopGenreMembership.create!(shop: shop, genre_node: node, source: "manual")
    Genres::Indexer.refresh!
    assert_equal "manual", shop.shop_genre_memberships.find_by!(genre_node: node).source
  end
  test "cycle and paths deeper than three levels are rejected" do
    assert_raises(ActiveRecord::RecordInvalid) { Genres::Graph.attach(genre_named("カフェ"), category("cafe")) }
    a = GenreNode.create!(key: "test:a", name: "詳細A")
    b = GenreNode.create!(key: "test:b", name: "詳細B")
    Genres::Graph.attach(genre_named("カフェ"), a)
    GenreLink.create!(parent: a, child: b)
    assert_raises(ArgumentError) { Genres::Graph.rebuild! }
  end
  test "dry run makes no database changes and zero shop genres are hidden" do
    before = [GenreNode.count, GenreAlias.count, ShopGenreMembership.count]
    Genres::Inventory.report
    assert_equal before, [GenreNode.count, GenreAlias.count, ShopGenreMembership.count]
    assert_empty Genres::Catalog.children(nil)
    genre_shop("カフェ", genre: "カフェ")
    assert_equal [category("cafe").id], Genres::Catalog.children(nil).map { |r| r[:id] }
  end
  test "symbol only original labels remain searchable rather than unclassified" do
    ["🚬", "・", "／"].each do |label|
      shop = genre_shop("記号業態", genre: "その他", genre_other: label)
      node = genre_named(label)
      assert_equal [shop.id], node.shop_scope.pluck(:id)
      assert_equal [node.id], Genres::Catalog.search(label).map { |row| row[:id] }
    end
  end
  test "published inventory snapshot plus all statuses has complete repeatable additive migration" do
    snapshot = JSON.parse(Rails.root.join("test/fixtures/files/genres-published-20261130.json").read)
    rows = snapshot.fetch("genres").each_with_index.map { |name, i| { name: "移行検証#{i}", genre: name, approved: false } }
    Shop.insert_all!(rows)
    raw_before = Shop.order(:id).pluck(:id, :genre, :genre_other)
    Genres::Bootstrap.call
    Genres::Indexer.refresh!
    first = [GenreNode.count, GenreAlias.count, GenreLink.count, ShopGenreMembership.count]
    Genres::Bootstrap.call
    Genres::Indexer.refresh!
    assert_equal first, [GenreNode.count, GenreAlias.count, GenreLink.count, ShopGenreMembership.count]
    assert_equal raw_before, Shop.order(:id).pluck(:id, :genre, :genre_other)
    report = Genres::Indexer.audit
    assert_equal 100.0, report[:classification_rate]
    assert_empty report[:missing]
    assert_empty report[:missing_shop_ids]
    assert_equal 12, GenreNode.where(category: true).count
  end

  test "full width space separates multiple genres without creating fabricated combined genres" do
    shop = genre_shop("複合表記", genre: "その他", genre_other: "ステーキ　洋食")
    assert_equal [genre_named("ステーキ").id, genre_named("洋食").id].sort, shop.shop_genre_memberships.pluck(:genre_node_id).sort
    assert_nil GenreAlias.find_by(normalized: GenreNode.normalize("ステーキ　洋食"))
    results = Genres::Catalog.search("ステーキ　洋食").map { |row| row[:id] }
    assert_includes results, genre_named("ステーキ").id
    assert_includes results, genre_named("洋食").id
  end

  test "audit rejects genres with aliases but no path to any category" do
    shop = genre_shop("孤立", genre: "その他", genre_other: "孤立ジャンル")
    genre_named("孤立ジャンル").parent_links.delete_all
    Genres::Graph.rebuild!
    report = Genres::Indexer.audit
    assert_includes report[:missing], "孤立ジャンル"
    assert_operator report[:classification_rate], :<, 100.0
  end

  test "a uniqueness race is retried without duplicate or lost memberships" do
    shop = genre_shop("並行登録", genre: "カフェ")
    original = ShopGenreMembership.method(:insert_all)
    attempts = 0
    replacement = lambda do |*args, **kwargs|
      attempts += 1
      raise ActiveRecord::RecordNotUnique, "concurrent new alias" if attempts == 1
      original.call(*args, **kwargs)
    end
    begin
      ShopGenreMembership.define_singleton_method(:insert_all, &replacement)
      Genres::Indexer.sync(shop)
    ensure
      ShopGenreMembership.define_singleton_method(:insert_all, original)
    end
    assert_equal 2, attempts
    assert_equal [genre_named("カフェ").id], shop.shop_genre_memberships.pluck(:genre_node_id)
  end

end
