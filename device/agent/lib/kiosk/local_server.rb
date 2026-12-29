# frozen_string_literal: true

require "erb"
require "json"
require "socket"
require "timeout"
require "uri"
require "kiosk/log"
require "kiosk/system"

module Kiosk
  # Serves the pages the kiosk draws for itself: the shut-down screen, the
  # launcher, "no connection" and the staff menu. They have to work with no
  # network. Listens on loopback only.
  class LocalServer
    WEB = File.expand_path("../../web", __dir__)
    ORIGIN = "http://127.0.0.1:7070"
    ASSETS = { "/mascot.png" => "image/png", "/booting.png" => "image/png", "/Figtree.ttf" => "font/ttf", "/ABeeZee.ttf" => "font/ttf",
               "/style.css" => "text/css", "/staff.css" => "text/css", "/page.js" => "text/javascript" }.freeze
    PAGES = %w[starting welcome screen launcher offline staff enroll camera].freeze
    MAX_BODY = 65_536 # A long list of allowed sites.

    def initialize(controller)
      @kiosk = controller
    end

    def run
      server = TCPServer.new("127.0.0.1", 7070)
      loop do
        client = server.accept
        Thread.new do
          Timeout.timeout(60) { serve(client) }
        rescue StandardError => e
          Kiosk.log "Local page: #{e.class}: #{e.message}"
        ensure
          client.close
        end
      end
    ensure
      server&.close
    end

    private

    def serve(client)
      method, target, = client.gets("\r\n", 8192).to_s.split
      headers = {}
      while (line = client.gets("\r\n", 8192)) && line != "\r\n"
        name, value = line.split(":", 2)
        headers[name.downcase] = value.to_s.strip
      end
      # Refuses names that merely resolve here, which is how a website would try.
      return respond(client, 403, "text/plain", "Forbidden") unless headers["host"] == "127.0.0.1:7070"

      path = target.to_s.split("?").first
      if method == "GET" then get(client, path)
      elsif method == "POST" && headers["origin"] == ORIGIN
        body = client.read([ headers["content-length"].to_i, MAX_BODY ].min)
        answer = post(path, JSON.parse(body.to_s.empty? ? "{}" : body))
        respond(client, answer ? 200 : 404, "application/json", JSON.generate(answer || {}))
      else respond(client, 403, "text/plain", "Forbidden")
      end
    end

    def get(client, path)
      if ASSETS.key?(path)
        respond(client, 200, ASSETS[path], File.binread("#{WEB}#{path}"))
      elsif path == "/staff" && !kiosk.staff_menu?
        respond(client, 404, "text/plain", "Not found")
      elsif PAGES.include?(name = path.delete_prefix("/"))
        respond(client, 200, "text/html; charset=utf-8", render(name))
      else respond(client, 404, "text/plain", "Not found")
      end
    end

    def respond(client, status, type, body)
      client.write("HTTP/1.1 #{status} #{status == 200 ? 'OK' : 'Error'}\r\nContent-Type: #{type}\r\n" \
        "Content-Length: #{body.bytesize}\r\nCache-Control: no-store\r\nX-Frame-Options: DENY\r\nConnection: close\r\n\r\n")
      client.write(body)
    end

    def render(name)
      content = ERB.new(File.read("#{WEB}/#{name}.html.erb"), trim_mode: "-").result(binding)
      ERB.new(File.read("#{WEB}/layout.html.erb"), trim_mode: "-").result(binding)
    end

    def h(text) = ERB::Util.html_escape(text)

    def kiosk = @kiosk

    # --- what the pages can ask for --------------------------------------------

    def post(path, input)
      case path
      when "/api/enroll"
        return if kiosk.enrolled?

        error = kiosk.enroll(input["code"].to_s)
        error ? { error: } : { ok: true }
      when "/api/home"
        kiosk.leave_staff_menu
        { ok: true }
      when %r{\A/api/staff/(\w+)\z}
        # Asked each time, so nothing works once the key is out.
        kiosk.staff_menu? ? staff($1, input) : { error: "This menu has closed. Open it again to carry on." }
      end
    end

    # What each page of the staff menu asks for when it opens.
    STAFF_PAGES = { "status" => "overview", "networks" => "wifi", "settings" => "settings" }.freeze

    def staff(request, input)
      kiosk.staff_page = STAFF_PAGES[request] if STAFF_PAGES.key?(request)
      case request
      when "status" then kiosk.diagnostics
      when "levels" then kiosk.levels
      when "adjust"
        kiosk.adjust(input["name"], input["value"])
        {}
      when "settings" then { settings: kiosk.settings_form }
      when "save" then kiosk.change_settings(input["changes"])
      when "terminal" then { error: kiosk.open_terminal }
      when "networks" then { networks: System.wifi_networks }
      when "join"
        error = System.join_wifi(input["ssid"].to_s, input["password"].to_s)
        kiosk.staff_action("wifi_joined", input["ssid"].to_s) unless error
        { error: }
      when "restart_browser"
        kiosk.staff_action("browser_restarted")
        kiosk.restart_browser && {}
      when "reboot", "poweroff"
        kiosk.staff_action(request == "reboot" ? "device_restarted" : "powered_off")
        sleep 0.5 # Let the record out before the network goes.
        System.public_send(request) && {}
      end
    end
  end
end
