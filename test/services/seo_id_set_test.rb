require "test_helper"

class SeoIdSetTest < ActiveSupport::TestCase
  test "exact encoding handles large gaps lookup intersections fingerprints and immutable replay" do
    values = [1, 2, 128, 129, 30_000, 2**62]
    set = values.each_with_object(SeoIdSet.new) { |id, result| result << id }.seal
    assert_equal values, set.to_a
    assert_equal values.size, set.size
    assert_equal values[2], set[2]
    assert_equal [128, 129], set[2, 2]
    assert_equal values, set
    assert_equal set, values
    assert_equal [2, 129], set & [2, 4, 129]
    assert_equal [2, 129], [2, 4, 129] & set
    assert_equal [], SeoIdSet::EMPTY
    values.each { |id| assert set.include?(id) }
    [0, -1, 127, 30_001, 2**62+1].each { |id| assert_not set.include?(id) }
    indexed = (1..1000).each_with_object(SeoIdSet.new) { |id, result| result << id * 3 }.seal
    assert indexed.include?(768)
    assert indexed.include?(3000)
    assert_not indexed.include?(2999)
    assert Marshal.load(Marshal.dump(indexed)).include?(1536)
    assert_equal [], set & []
    assert_equal [], SeoIdSet::EMPTY & set
    assert_equal Digest::SHA256.hexdigest(values.join(",")), SeoIdSet.fingerprint(set)
    restored = Marshal.load(Marshal.dump(set))
    assert_equal set, restored
    assert restored.frozen?
    assert restored.instance_variable_get(:@bytes).frozen?
    assert_raises(FrozenError) { restored << 2**63 }
    assert_raises(ArgumentError) { SeoIdSet.new << -1 }
    assert_raises(ArgumentError) { SeoIdSet.new.push(1).push(1) }
    assert_raises(IOError) { Marshal.dump(SeoIdSet.new.push(1)) }
  end
end
