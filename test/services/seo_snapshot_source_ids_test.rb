require "test_helper"

class SeoSnapshotSourceIdsTest < ActiveSupport::TestCase
  setup do
    now = Time.current
    records = [
      { name: "approved source", approved: true, on_hold: false },
      { name: "confirmed nonsmoking source", approved: false, on_hold: true, hold_reason: "was_non_smoking" },
      { name: "held source", approved: true, on_hold: true },
      { name: "private source", approved: false, on_hold: false }
    ]
    @ids = Shop.insert_all!(records.map { |row| { genre: "カフェ", created_at: now, updated_at: now, hold_reason: nil }.merge(row) }, returning: %w[id]).rows.flatten
  end

  test "fresh public and approved IDs exactly match the source without replaying payloads" do
    source = SeoSnapshotSource.new
    expected = Shop.public_listing.reorder(:id).pluck(:id)
    approved = Shop.approved.reorder(:id).pluck(:id)
    store = source.public_rows
    store.define_singleton_method(:each) { |*| raise "ID consumers must not decode schedules again" }
    assert_equal expected, source.public_ids
    assert_equal approved, source.approved_ids
    assert source.public_ids.frozen?
    assert source.approved_ids.frozen?
    assert_raises(FrozenError) { source.public_ids << -1 }
    Shop.where(id: @ids.first).update_all(approved: false)
    fresh = SeoSnapshotSource.new
    refute_includes fresh.approved_ids, @ids.first
    assert_includes source.approved_ids, @ids.first, "a build retains its own input IDs"
  ensure
    source&.close
    fresh&.close
  end

  test "hierarchical memberships keep visibility and ancestor deduplication without source replay" do
    parent = AreaNode.create!(key: "source-id-parent", name: "親", kind: "major")
    child = AreaNode.create!(key: "source-id-child", name: "子", kind: "station")
    AreaClosure.insert_all!([ { ancestor_id: parent.id, descendant_id: parent.id },
      { ancestor_id: parent.id, descendant_id: child.id } ])
    now = Time.current
    ShopAreaMembership.insert_all!([ [ @ids[0], parent.id ], [ @ids[0], child.id ], [ @ids[1], child.id ], [ @ids[2], child.id ] ].map do |shop, node|
      { shop_id: shop, area_node_id: node, source: "automatic" }
    end)
    source = SeoSnapshotSource.new
    source.public_rows.define_singleton_method(:each) { |*| raise "membership IDs must not decode schedules" }
    result = source.memberships(ShopAreaMembership, :area_node_id, AreaClosure, [ parent.id ])
    assert_equal [ @ids.first ], result.fetch(parent.id).to_a
  ensure
    source&.close
  end

  test "listing signals retain exact totals and counts with no ID-only replay" do
    now = Time.current
    ShopClick.insert_all!([ { shop_id: @ids.first, kind: "map_click", created_at: now, updated_at: now } ])
    SeoSnapshot.building do
      source = SeoSnapshot.builder
      source.public_rows.define_singleton_method(:each) { |*| raise "signal IDs must not decode schedules" }
      result = PublicListingSignals.build(now: now)
      assert_equal source.public_ids.size, result.fetch("total")
      assert_equal ShopClick.where(shop_id: source.public_ids).group(:shop_id).count, result.fetch("clicks")
    end
  end
  test "complete SEO generation is identical to the former ID-only spool replays" do
    original_public = SeoSnapshotSource.instance_method(:public_ids)
    original_approved = SeoSnapshotSource.instance_method(:approved_ids)
    travel_to(Time.current.change(usec: 0)) do
      current = SeoSnapshot.build
      begin
        SeoSnapshotSource.define_method(:public_ids) { public_rows.map { |row| row.fetch(:id) } }
        SeoSnapshotSource.define_method(:approved_ids) { approved_rows.map { |row| row.fetch(:id) } }
        prior = SeoSnapshot.build
      ensure
        SeoSnapshotSource.define_method(:public_ids, original_public)
        SeoSnapshotSource.define_method(:approved_ids, original_approved)
      end
      assert_equal prior.fetch("source_shop_count"), current.fetch("source_shop_count")
      assert_equal prior.fetch("source_rows_digest"), current.fetch("source_rows_digest")
      assert_equal prior.fetch("sections").keys, current.fetch("sections").keys
      prior.fetch("sections").each { |key, value| assert_equal value, current.fetch("sections").fetch(key), key.to_s }
    end
  end
end
