# frozen_string_literal: true

require "uri"

module Kiosk
  # Decides which addresses the browser may show.
  #
  # This is checked twice. Chromium's own policy blocks page loads before they
  # happen; the agent then checks every address the page moves to, because a
  # single-page site can change its path without loading anything.
  class Allowlist
    LOCAL = "http://127.0.0.1:7070"

    def initialize(rules)
      @patterns = rules.fetch("patterns", [])
      @pages = rules.fetch("pages", [])
    end

    def allowed?(address)
      return true if address.start_with?("#{LOCAL}/") || address == "about:blank"

      uri = URI(address)
      return false unless uri.is_a?(URI::HTTP) && uri.host

      @pages.any? { |page| same_page?(uri, URI(page)) } || @patterns.any? { |pattern| match?(uri, pattern) }
    rescue URI::InvalidURIError
      # Browsers accept a few characters Ruby does not. Judge the part that matters.
      trimmed = address[%r{\Ahttps?://[^?#]+}]
      trimmed && trimmed != address ? allowed?(trimmed) : false
    end

    # In Chromium's URLAllowlist syntax. Its path matching is by prefix, so it
    # is slightly looser than allowed? and the agent makes up the difference.
    def to_policy
      [ "127.0.0.1:7070", *@patterns, *@pages.map { |page| page.sub(/[?#].*\z/, "") } ].uniq
    end

    # Origins to grant the camera and so on, in Chromium's content-setting syntax.
    def origins
      hosts = @patterns.map { |pattern| pattern.split("/").first } + @pages.map { |page| host_and_port(URI(page)) }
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

    def match?(uri, pattern)
      host, path = pattern.split("/", 2)
      host, port = host.split(":")
      name = uri.host.downcase
      return false unless name == host || name.end_with?(".#{host}")
      return false unless port ? uri.port == port.to_i : uri.port == uri.default_port
      return true unless path

      # "check-in" covers /check-in and /check-in/desk, but not /check-in-admin.
      # Dots are resolved first so /check-in/../admin is judged as /admin.
      actual = File.expand_path(URI.decode_www_form_component(uri.path.empty? ? "/" : uri.path), "/")
      actual == "/#{path}" || actual.start_with?("/#{path}/")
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
