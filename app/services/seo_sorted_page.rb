# frozen_string_literal: true

# Keep the common first pages in a small sorted buffer. Deep pages merge
# anonymous sorted runs instead of retaining every annotated inventory row.
class SeoSortedPage
  BUFFER_SIZE = 500
  attr_reader :total_count

  def initialize(page:, per: 50, &key)
    @page, @per, @key = [page.to_i, 1].max, per, key
    @offset = (@page - 1) * @per
    @maximum = @offset + @per
    @small = @maximum <= 1_000
    @buffer, @runs, @total_count = [], [], 0
  end

  def add(row)
    @total_count += 1
    if @small
      pair = [@key.call(row), row]
      index = @buffer.bsearch_index { |item| (item.first <=> pair.first) >= 0 } || @buffer.size
      @buffer.insert(index, pair) if index < @maximum
      @buffer.pop if @buffer.size > @maximum
    else
      @buffer << row
      flush if @buffer.size >= BUFFER_SIZE
    end
  end

  def result
    return @buffer.drop(@offset).first(@per).map(&:last) if @small
    flush
    heads = @runs.filter_map do |run|
      iterator = run.each
      row = iterator.next
      [@key.call(row), row, iterator]
    rescue StopIteration
      nil
    end.sort_by(&:first)
    selected, index = [], 0
    until heads.empty? || index >= @maximum
      _key, row, iterator = heads.shift
      selected << row if index >= @offset
      index += 1
      begin
        next_row = iterator.next
        pair = [@key.call(next_row), next_row, iterator]
        insertion = heads.bsearch_index { |item| (item.first <=> pair.first) >= 0 } || heads.size
        heads.insert(insertion, pair)
      rescue StopIteration
        # This sorted run is exhausted.
      end
    end
    selected
  ensure
    close
  end

  def close
    @runs.each(&:close)
  end

  private

  def flush
    return if @buffer.empty?
    run = SeoSourceRows.new
    @runs << run
    @buffer.sort_by!(&@key)
    @buffer.each { |row| run << row }
    run.seal
    @buffer.clear
  end
end
