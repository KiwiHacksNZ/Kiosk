require "uri"

# Web addresses and the domain or path patterns a kiosk can be locked to.
module WebAddress
  HOST = /(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)*[a-z0-9](?:[a-z0-9-]*[a-z0-9])?/i
  PATTERN = %r{\A(?:https?://)?(?:\*\.)?#{HOST}(?::\d{1,5})?(?:/[^\s?#*]*)?\z}i

  module_function

  def valid?(url)
    uri = URI.parse(url.to_s)
    uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.nil? && url.match?(/\A[^\s"'<>\\]+\z/)
  rescue URI::InvalidURIError
    false
  end

  def valid_pattern?(pattern)
    pattern.to_s.match?(PATTERN)
  end

  # The pattern that locks a kiosk to the site a page is on.
  def site_pattern(url)
    uri = URI.parse(url)
    [ uri.host.downcase, (uri.port unless uri.port == uri.default_port) ].compact.join(":")
  end

  # The form the device matches against: no scheme, no wildcard, no trailing slash.
  def normalize_pattern(pattern)
    host, path = pattern.to_s.strip.sub(%r{\Ahttps?://}i, "").delete_prefix("*.").split("/", 2)
    path = path.to_s.chomp("/")
    path.empty? ? host.downcase : "#{host.downcase}/#{path}"
  end
end
