# frozen_string_literal: true

require "zlib"
require "tempfile"

# Private build checkpoints are never a public generation. Each section is
# reused only after fresh source rows and all its dependencies match exactly.
class SeoSnapshotCheckpoint
  def initialize(directory: SeoSnapshot.path.dirname.join("checkpoints-v1"))
    @directory = Pathname(directory)
  end

  def read(section, signature)
    return unless signature
    file = @directory.join("#{section}.marshal.gz")
    return unless file.file?
    payload = Zlib::GzipReader.open(file) { |stream| Marshal.load(stream) }
    payload.fetch("value") if payload["signature"] == signature
  rescue SystemCallError, Zlib::Error, EOFError, TypeError, ArgumentError, KeyError => error
    Rails.logger.warn("[SeoSnapshotCheckpoint] ignored section=#{section} class=#{error.class}")
    nil
  end

  def write(section, signature, value)
    return unless signature
    FileUtils.mkdir_p(@directory, mode: 0o700)
    temporary = Tempfile.new("checkpoint", @directory)
    temporary.binmode
    writer = Zlib::GzipWriter.new(temporary, Zlib::BEST_SPEED)
    Marshal.dump({ "signature" => signature, "value" => value }, SeoSnapshot::CooperativeWriter.new(writer))
    writer.finish
    temporary.flush
    temporary.fsync
    File.rename(temporary.path, @directory.join("#{section}.marshal.gz"))
  ensure
    temporary&.close!
  end

  def invalidate!
    SeoSnapshotSource::REUSABLE.each do |section|
      file = @directory.join("#{section}.marshal.gz")
      File.unlink(file) if file.file?
    end
  end

  def implementation_signature
    @implementation_signature ||= begin
      digest = Digest::SHA256.new
      files = Dir[Rails.root.join("app/{services,models}/**/*.rb").to_s].sort +
        Dir[Rails.root.join("config/seo/**/*").to_s].select { |path| File.file?(path) }.sort + [Rails.root.join("config/routes.rb").to_s]
      files.each do |path|
        digest.update(path.delete_prefix(Rails.root.to_s))
        File.open(path, "rb") do |file|
          while (bytes = file.read(65_536))
            digest.update(bytes)
          end
        end
        SeoRefreshBudget.checkpoint
      end
      digest.hexdigest
    end
  end
end
