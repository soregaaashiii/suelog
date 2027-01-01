require "test_helper"

class SeoSourceRowsTest < ActiveSupport::TestCase
  test "replays independent rows with exact scalar types and nested enumeration" do
    store = SeoSourceRows.new
    original = [{ id: 1, name: "東京", schedule: { "a" => [nil, false, 1.5] } }, { id: 2, name: "大阪" }]
    original.each { |row| store << row }
    store.seal
    assert_equal 2, store.size
    assert_equal original, store.to_a
    store.first[:name].replace("変更")
    assert_equal original, store.to_a
    assert_equal [[1, [1,2]], [2, [1,2]]], store.map { |row| [row[:id], store.map { |nested| nested[:id] }] }
    assert_nil store.instance_variable_get(:@file).path, "no named file survives process death"
    assert_raises(IOError) { store << {} }
    view = SeoSourceRows::View.new(store, filter: ->(row) { row[:id] == 2 }, transform: ->(row) { row.merge(extra: true) })
    assert_equal 1, view.size
    assert_equal [original.last.merge(extra: true)], view.to_a
  ensure
    store&.close
  end

  test "unsealed closed and truncated rows are never accepted as a complete source" do
    store = SeoSourceRows.new
    assert_raises(IOError) { store.to_a }
    store << { id: 1 }
    store.seal
    store.instance_variable_get(:@file).truncate(9)
    assert_raises(EOFError) { store.to_a }
    store.close
    assert_raises(IOError) { store.to_a }
  ensure
    store&.close
  end

  test "building always closes its private source on failure and restores nested state" do
    source = nil
    assert_raises(RuntimeError) do
      SeoSnapshot.building do
        source = SeoSnapshot.builder
        source.public_rows
        SeoSnapshot.building { assert_same source, SeoSnapshot.builder }
        raise "interrupted"
      end
    end
    assert_nil SeoSnapshot.builder
    assert_raises(IOError) { source.public_rows.to_a }
  end
end
