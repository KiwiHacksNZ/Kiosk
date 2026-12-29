# frozen_string_literal: true

require "ipaddr"
require "uri"

module Kiosk
  # Decides which addresses the browser may show.
  #
  # This is checked twice. Chromium's own policy blocks page loads before they
  # happen; the agent then checks every address the page moves to, because a
  # single-page site can change its path without loading anything.
  class Allowlist
    LOCAL = "http://127.0.0.1:7070"
    ANYWHERE = [ "http://*", "https://*" ].freeze
    # The machine itself, where Chromium's debugging port is. Opening every
    # site must not open that.
    OWN_HOSTS = [ "localhost", "127.0.0.1", "0.0.0.0", "[::1]", "[::]" ].freeze
    OWN_NETWORKS = %w[127.0.0.0/8 0.0.0.0/8 ::1 ::].map { |range| IPAddr.new(range) }.freeze

    def initialize(rules)
      @patterns = rules.fetch("patterns", [])
      @pages = rules.fetch("pages", [])
      @blocked = rules.fetch("blocked", [])
      @unrestricted = rules.fetch("unrestricted", false)
    end

    def unrestricted? = @unrestricted

    def allowed?(address)
      return true if address.start_with?("#{LOCAL}/") || address == "about:blank"

      uri = URI(address)
      return false unless uri.is_a?(URI::HTTP) && uri.host

      return true if @pages.any? { |page| same_page?(uri, URI(page)) }
      return false if @blocked.any? { |pattern| match?(uri, pattern, any_port: true) }
      return true if @patterns.any? { |pattern| match?(uri, pattern) && (!pattern.include?("*") || !own_machine?(uri)) }

      @unrestricted && !own_machine?(uri)
    rescue URI::InvalidURIError
      # Browsers accept a few characters Ruby does not. Judge the part that matters.
      origin, path = address.match(%r{\A(https?://[^/?#]+)([^?#]*)}i)&.captures
      tidied = "#{origin}#{path.gsub(/%(?!\h\h)|[^\w\-.~\/%!$&'()*+,;=:@]/) { |odd| URI.encode_uri_component(odd) }}" if origin
      tidied && tidied != address ? allowed?(tidied) : false
    rescue ArgumentError # Such as a null byte in the path.
      false
    end

    # In Chromium's URLAllowlist syntax. It matches paths by prefix and has no
    # wildcards inside a name, so it is looser than allowed? and the agent makes
    # up the difference.
    def to_policy
      sites = @unrestricted ? ANYWHERE : @patterns.flat_map { |pattern| loosened(pattern) } - @blocked
      [ "127.0.0.1:7070", *sites, *@pages.map { |page| page.sub(/[?#].*\z/, "") } ].uniq
    end

    # In Chromium's URLBlocklist syntax. This one must never be stricter than
    # allowed?, so what cannot be said exactly is left to the agent.
    def to_blocklist
      exact = @blocked.reject { |pattern| pattern.include?("*") }
      [ "*", *OWN_HOSTS, *exact.map { |pattern| pattern.include?("/") ? "#{pattern}/" : pattern } ].uniq
    end

    # The same rules for the page itself, which uses them to stop a link before
    # anything happens. Only a courtesy: Chromium and allowed? are what enforce them.
    def to_page
      { unrestricted: @unrestricted, pages: @pages.map { |page| page.sub(/[?#].*\z/, "").chomp("/") },
        allowed: @patterns.map { |pattern| expressions(pattern) }, blocked: @blocked.map { |pattern| expressions(pattern) } }
    end

    # Origins to grant the camera and so on, in Chromium's content-setting syntax.
    # It has no wildcards inside a name, so those sites have to ask.
    def origins
      hosts = @patterns.map { |pattern| pattern.split("/").first }.reject { |host| host.include?("*") } + @pages.map { |page| host_and_port(URI(page)) }
      hosts.uniq.flat_map do |host|
        ip_or_local = host.match?(/\A(\d+\.){3}\d+(:\d+)?\z/) || host.start_with?("localhost")
        ip_or_local ? [ "http://#{host}", "https://#{host}" ] : [ "[*.]#{host}" ]
      end
    end

    # Named pages without https, by origin. Only exact pages an admin typed in,
    # never everything a pattern could match.
    def insecure_origins
      @pages.map { |page| URI(page) }.select { |page| page.scheme == "http" }.map { |page| "http://#{host_and_port(page)}" }.uniq
    end

    private

    def match?(uri, pattern, any_port: false)
      host, port, path = expressions(pattern)
      return false unless uri.host.downcase.chomp(".").match?(/\A#{host}\z/)
      return false unless port ? uri.port == port.to_i : any_port || uri.port == uri.default_port
      return true unless path

      # "check-in" covers /check-in and /check-in/desk, but not /check-in-admin.
      # Dots are resolved first so /check-in/../admin is judged as /admin.
      actual = File.expand_path(URI.decode_uri_component(uri.path.empty? ? "/" : uri.path).scrub, "/")
      actual.match?(/\A#{path}\z/m)
    end

    # What the host and the path have to match, in a form JavaScript shares.
    def expressions(pattern)
      host, path = pattern.split("/", 2)
      host, port = host.split(":")
      [ "(?:.+\\.)?#{wildcard(host, '[^.]*')}", port, ("/#{wildcard(path, '[^/]*')}(?:/.*)?" if path) ]
    end

    # Each * stays within its own part, so example.* is not example.com.evil.net.
    def wildcard(text, any) = text.split("*", -1).map { |part| Regexp.escape(part) }.join(any)

    # The narrowest thing Chromium can be told that still covers the pattern.
    def loosened(pattern)
      return [ pattern ] unless pattern.include?("*")

      host, path = pattern.split("/", 2)
      host, port = host.split(":")
      parent = host.rpartition("*").last.partition(".").last if host.include?("*")
      return ANYWHERE if parent&.empty?

      path &&= path.partition("*").first
      [ [ [ parent || host, port ].compact.join(":"), path ].compact.join("/") ]
    end

    def own_machine?(uri)
      name = uri.host.downcase.chomp(".")
      return true if name == "localhost" || name.end_with?(".localhost")

      address = IPAddr.new(name).native
      OWN_NETWORKS.any? { |network| network.include?(address) }
    rescue IPAddr::Error
      false # A name rather than a number.
    end

    def same_page?(uri, page)
      host_and_port(uri) == host_and_port(page) && uri.scheme == page.scheme &&
        uri.path.chomp("/") == page.path.chomp("/")
    end

    def host_and_port(uri)
      uri.port == uri.default_port ? uri.host.downcase : "#{uri.host.downcase}:#{uri.port}"
    end
  end
end
