# frozen_string_literal: true

require "tempfile"

# Build-only, replayable scalar rows. The anonymous file disappears even if the
# process is killed. Independent pread cursors allow nested enumerations without
# retaining all shop payloads or repeating database reads.
class SeoSourceRows
  include Enumerable
  attr_reader :size

  def initialize
    @file = Tempfile.new("seo-source", Rails.root.join("tmp"))
    @file.binmode
    @file.unlink
    @size = 0
    @sealed = false
  end

  def <<(row)
    raise IOError, "source already sealed" if @sealed
    bytes = Marshal.dump(row)
    @file.write([bytes.bytesize].pack("Q>"))
    @file.write(bytes)
    @size += 1
    self
  end

  def seal
    @file.flush
    @sealed = true
    self
  end

  def each
    return enum_for(:each) unless block_given?
    raise IOError, "source not sealed" unless @sealed
    raise IOError, "source closed" if @file.closed?
    offset = 0
    @size.times do |index|
      header = @file.pread(8, offset)
      raise EOFError, "incomplete SEO source header" unless header.bytesize == 8
      length = header.unpack1("Q>")
      bytes = @file.pread(length, offset + 8)
      raise EOFError, "incomplete SEO source row" unless bytes.bytesize == length
      yield Marshal.load(bytes) # Only our private, unlinked build file.
      offset += 8 + length
      SeoRefreshBudget.checkpoint if (index % 64).zero?
    end
    self
  end

  def close = @file.close!

  class View
    include Enumerable
    def initialize(source, size: nil, filter: nil, transform: nil)
      @source, @size, @filter, @transform = source, size, filter, transform
    end
    def each
      return enum_for(:each) unless block_given?
      @source.each do |row|
        next if @filter && !@filter.call(row)
        yield(@transform ? @transform.call(row) : row)
      end
      self
    end
    def size = @size ||= count
  end
end
