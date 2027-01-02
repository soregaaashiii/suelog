# frozen_string_literal: true

# Selected, reviewed assets are generated offline and shipped with the release.
# Public requests only check a fixed hashed filename; no rendering, DB or API.
class SocialPreview
  DIRECTORY = Rails.root.join("public/social-previews")
  def self.filename(path) = "#{Digest::SHA256.hexdigest(path)}.png"
  def self.image_path(path)
    file = DIRECTORY.join(filename(path))
    "/social-previews/#{file.basename}?v=#{file.mtime.to_i}" if file.file?
  rescue Errno::ENOENT, Errno::EACCES
    nil
  end

  def self.title_for(path)
    return unless path.is_a?(String) && path.bytesize <= 500 && path.start_with?("/") && !path.match?(/[?#\\]/)
    return SearchConsolePageCatalog::MAIN_PAGES[path] if SearchConsolePageCatalog::MAIN_PAGES.key?(path) && path != "/statistics"
    return "掲載店舗データ" if path == "/statistics" && PublicAreaStatistics.new.available?
    if (match = path.match(%r{\A/shops/([1-9][0-9]{0,17})\z}))
      return Shop.approved.where(id: match[1]).pick(:name)
    end
    if (match = path.match(%r{\A/articles/([a-z0-9-]{1,200})\z}))
      return Article.published.where(slug: match[1]).pick(:title)
    end
    SeoPageCatalog.new.each_row.find { |row| row[:path] == path && row[:status] == "index" }&.fetch(:label)
  end

  def self.generate(paths, directory: DIRECTORY, renderer: nil)
    raise ArgumentError, "1〜50件の明示的なパスを指定してください" unless paths.is_a?(Array) && paths.size.between?(1, 50)
    # Resolve and validate before rendering. Never manufacture a title for an unknown URL.
    entries = paths.uniq.map { |path| [ path, title_for(path) || raise(ArgumentError, "公開対象外のパス: #{path}") ] }
    renderer ||= method(:render_png)
    FileUtils.mkdir_p(directory)
    entries.each do |path, title|
      target = Pathname(directory).join(filename(path))
      temporary = target.sub_ext(".#{SecureRandom.hex(8)}.tmp.png")
      begin
        renderer.call(title, temporary)
        raise "invalid PNG" unless temporary.file? && temporary.binread(8) == "\x89PNG\r\n\x1a\n".b
        File.rename(temporary, target) # failed generation never replaces a good image
      ensure
        temporary.delete if temporary.exist?
      end
    end
    entries.map(&:first)
  end

  def self.render_png(title, target)
    # Development/test dependency only. Run on a workstation, never a web process.
    require "selenium-webdriver"
    require "tempfile"
    options = Selenium::WebDriver::Chrome::Options.new
    %w[--headless=new --disable-gpu --no-sandbox --window-size=1400,900].each { |flag| options.add_argument(flag) }
    driver = Selenium::WebDriver.for(:chrome, options: options)
    Tempfile.create([ "suelog-social-preview", ".html" ]) do |file|
      heading = ERB::Util.html_escape(title.to_s.first(72))
      file.write(<<~HTML)
        <!doctype html><html lang="ja"><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'"><style>
        *{box-sizing:border-box}body{margin:0}main{width:1200px;height:630px;padding:62px 70px;background:#0b0b0b;color:#f5f0e5;font-family:Arial,'Hiragino Sans','Noto Sans CJK JP',sans-serif;border:4px solid #b49a50}
        strong{color:#d5b966;font-size:40px}h1{font-size:55px;line-height:1.5;margin:48px 0 30px;overflow-wrap:anywhere;max-height:248px;overflow:hidden}p{font-size:26px;color:#c5bca6}
        </style><main><strong>吸えログ / suelog.jp</strong><h1>#{heading}</h1><p>掲載情報・確認状況を店舗ページでチェック</p></main></html>
      HTML
      file.flush
      driver.navigate.to("file://#{file.path}")
      driver.find_element(css: "main").save_screenshot(target.to_s)
    end
  ensure
    driver&.quit
  end
end
