require "uri"

# Web addresses and the domain or path patterns a kiosk can be locked to.
module WebAddress
  HOST = /(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)*[a-z0-9](?:[a-z0-9-]*[a-z0-9])?/i
  LABEL = /[a-z0-9*](?:[a-z0-9*-]*[a-z0-9*])?/i
  # At least one letter or digit in the domain: a lone * would be every site,
  # which has a setting of its own.
  PATTERN = %r{\A(?:https?://)?(?=[^/:]*[a-z0-9])(?:#{LABEL}\.)*#{LABEL}(?::\d{1,5})?(?:/[^\s?#]*)?\z}i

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

  # The form the device matches against: no scheme, no trailing slash, and none of
  # the wildcards that change nothing, at the very start and end.
  def normalize_pattern(pattern)
    host, path = pattern.to_s.strip.sub(%r{\Ahttps?://}i, "").delete_prefix("*.").split("/", 2)
    path = "/#{path}".sub(%r{(?:/\*?)+\z}, "").delete_prefix("/")
    path.empty? ? host.downcase : "#{host.downcase}/#{path}"
  end
end
