# frozen_string_literal: true

# Exact increasing IDs encoded as BER unsigned deltas. This is lossless storage,
# not a probabilistic duplicate detector. A page expands its own IDs only when a
# current listing SQL predicate needs an Array.
class SeoIdSet
  include Enumerable
  attr_reader :size
  alias length size

  def initialize
    @bytes, @size, @last = "".b, 0, 0
  end

  def <<(id)
    raise ArgumentError, "SEO IDs must be positive and strictly increasing" unless id.is_a?(Integer) && id > @last
    @bytes << [id - @last].pack("w")
    @last, @size = id, @size + 1
    self
  end
  alias push <<

  def seal
    @bytes.freeze
    freeze
  end

  def each
    return enum_for(:each) unless block_given?
    id, delta = 0, 0
    @bytes.each_byte do |byte|
      delta = (delta << 7) | (byte & 0x7f)
      if byte < 0x80
        id += delta
        yield id
        delta = 0
      end
    end
    self
  end

  def empty? = @size.zero?
  def to_ary = to_a
  def sort = self
  def [](index, length = nil) = length ? to_a[index, length] : to_a[index]

  def ==(other)
    return @size == other.size && @bytes == other.instance_variable_get(:@bytes) if other.is_a?(SeoIdSet)
    other.is_a?(Array) && to_a == other
  end

  def &(other)
    left, right = each, other.sort.each
    matches = []
    a, b = left.next, right.next
    loop do
      if a == b
        matches << a
        a, b = left.next, right.next
      elsif a < b
        a = left.next
      else
        b = right.next
      end
    end
    matches
  rescue StopIteration
    matches
  end

  def self.fingerprint(ids)
    digest = Digest::SHA256.new
    first = true
    ids.sort.each do |id|
      digest.update(",") unless first
      digest.update(id.to_s)
      first = false
    end
    digest.hexdigest
  end

  def marshal_dump
    raise IOError, "unfinished SEO ID set" unless frozen?
    [@bytes, @size, @last]
  end

  def marshal_load(values)
    @bytes, @size, @last = values
    @bytes.freeze
    freeze
  end

  EMPTY = new.seal
end
