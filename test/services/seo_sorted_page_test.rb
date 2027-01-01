require "test_helper"

class SeoSortedPageTest < ActiveSupport::TestCase
  test "first and deep pages agree with full sorting without keeping all row payloads" do
    rows = (0...2_100).map { |i| { path: "/page/#{i}", count: i % 97 } }.shuffle(random: Random.new(3))
    key = ->(row) { [-row[:count], row[:path]] }
    expected = rows.sort_by(&key)
    [1, 2, 20, 21, 40, 43, 100].each do |page|
      sorter = SeoSortedPage.new(page: page, &key)
      rows.each { |row| sorter.add(row) }
      assert_equal 2_100, sorter.total_count
      assert_equal expected.drop((page-1)*50).first(50), sorter.result
      assert_operator sorter.instance_variable_get(:@buffer).size, :<=, 1_000
      assert sorter.instance_variable_get(:@runs).all? { |run| run.instance_variable_get(:@file).closed? }
    ensure
      sorter&.close
    end
  end
end
