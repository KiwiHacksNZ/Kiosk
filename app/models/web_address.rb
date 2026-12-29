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

  # What to allow for a page: the sites listed with it, and its own unless the
  # list already says which parts of that to allow.
  def patterns_for(url, listed)
    own = normalize_pattern(site_pattern(url))
    listed.any? { |pattern| about_host?(normalize_pattern(pattern), own) } ? listed : [ *listed, own ]
  end

  def about_host?(pattern, site)
    name = pattern.split("/").first.split("*", -1).map { |part| Regexp.escape(part) }.join("[^.]*")
    site.match?(/\A(?:.+\.)?#{name}\z/)
  end

  # The form the device matches against: no scheme, no trailing slash, and none of
  # the wildcards that change nothing, at the very start and end. No www. either:
  # sites send people to and from it, and a domain covers its subdomains anyway.
  def normalize_pattern(pattern)
    host, path = pattern.to_s.strip.sub(%r{\Ahttps?://}i, "").delete_prefix("*.").sub(/\Awww\.(?=[^\/]+\.)/i, "").split("/", 2)
    path = "/#{path}".sub(%r{(?:/\*?)+\z}, "").delete_prefix("/")
    path.empty? ? host.downcase : "#{host.downcase}/#{path}"
  end
end
