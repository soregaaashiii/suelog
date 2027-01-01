require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1200, 900 ] do |options|
    options.add_argument("--no-sandbox")
    options.add_argument("--disable-dev-shm-usage")
  end
end

# Capybara 3.40 clears origin '*', which newer Chrome rejects. Preserve the
# normal reset and clear the actual application origin only for that specific
# protocol incompatibility. Other browser failures must still fail the test.
require "capybara/selenium/driver_specializations/chrome_driver"
module SystemTestChromeOriginReset
  def reset!
    if @browser
      uri = URI.parse(current_url)
      origin = "#{uri.scheme}://#{uri.host}:#{uri.port}" if %w[http https].include?(uri.scheme) && uri.host
    end
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => error
    raise unless error.message.include?("* is not a valid URL") && origin
    execute_cdp("Network.clearBrowserCookies")
    execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: storage_types_to_clear)
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(SystemTestChromeOriginReset)

# Chrome159 can report a detached node as UnknownError rather than the W3C
# stale-element error. Map that exact protocol message so Capybara refinds the
# node for selects, visibility checks and other normal element commands.
module SystemTestChromeStaleNode
  def execute(*arguments, **options)
    super
  rescue Selenium::WebDriver::Error::UnknownError => error
    raise unless error.message.include?("Node with given id does not belong to the document")
    raise Selenium::WebDriver::Error::StaleElementReferenceError, error.message
  end
end
Selenium::WebDriver::Remote::Bridge.prepend(SystemTestChromeStaleNode)
