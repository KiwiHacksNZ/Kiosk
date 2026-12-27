# frozen_string_literal: true

require "json"
require "net/http"
require "kiosk/log"
require "kiosk/web_socket"

module Kiosk
  # The connection to the dashboard. The kiosk always dials out, so the device
  # needs no open ports and works behind any network that allows HTTPS.
  class ServerLink
    IDENTIFIER = JSON.generate(channel: "DeviceChannel")
    # Action Cable pings every 3 seconds. Missing several means the line is dead,
    # even if the network has not noticed yet.
    SILENCE_LIMIT = 12

    attr_reader :server

    def initialize(server:, token:)
      @server = server
      @token = token
    end

    # Connects and stays connected, yielding each message. Yields
    # "connected", "disconnected" and "removed" for changes to the link itself.
    def run
      failures = 0
      refusals = 0
      until @stopped
        begin
          listen do |message|
            failures = refusals = 0 if message["type"] == "connected"
            yield message
          end
        rescue Refused
          refusals += 1
          # Once could be a hiccup during a deploy. Three in a row is an answer.
          yield({ "type" => "removed" }) if refusals == 3
        rescue StandardError => e
          Kiosk.log "Dashboard connection lost: #{e.message}" if failures.zero?
        ensure
          was_up = @subscribed
          @subscribed = false
          @socket&.close
          yield({ "type" => "disconnected" }) if was_up
        end
        failures += 1
        # Spread out, so a fleet does not return all at once after an outage.
        sleep([ 2**[ failures, 5 ].min, 30 ].min * rand(0.5..1.0)) unless @stopped
      end
    end

    def connected? = @subscribed

    def stop
      @stopped = true
      @socket&.close
    end

    # Returns whether the message was sent. Reports are about the present, so
    # anything that cannot go now is dropped rather than queued.
    def perform(action, data = {})
      return false unless @subscribed

      @socket.send_text(JSON.generate(command: "message", identifier: IDENTIFIER, data: JSON.generate(data.merge(action:))))
      true
    rescue WebSocket::Closed
      false
    end

    def upload(path, image) = request(Net::HTTP::Post, path, image)

    def delete(path) = request(Net::HTTP::Delete, path)

    # Trades a code for a token. Returns { "token" => ... } or { "error" => ... }.
    def self.enroll(server, code)
      response = Net::HTTP.post_form(URI("#{server}/device/enroll"), "code" => code)
      response.body.to_s.lines(chomp: true).to_h { |line| line.split("=", 2) }.slice("token", "error")
    rescue StandardError
      { "error" => "Can't reach the dashboard. Check the network." }
    end

    private

    class Refused < StandardError; end

    def listen
      @socket = WebSocket.new("#{@server.sub(/\Ahttp/, 'ws')}/cable", headers: {
        "Origin" => @server, "Authorization" => "Bearer #{@token}", "Sec-WebSocket-Protocol" => "actioncable-v1-json"
      })
      loop do
        frame = JSON.parse(@socket.receive(timeout: SILENCE_LIMIT))
        case frame["type"]
        when "welcome" then @socket.send_text(JSON.generate(command: "subscribe", identifier: IDENTIFIER))
        when "confirm_subscription"
          @subscribed = true
          yield({ "type" => "connected" })
        when "reject_subscription" then raise Refused
        when "disconnect"
          raise Refused if frame["reason"] == "unauthorized"

          raise WebSocket::Closed, "server is restarting"
        when "ping" then nil
        else yield frame["message"] if frame["message"].is_a?(Hash)
        end
      end
    end

    def request(type, path, body = nil)
      uri = URI("#{@server}#{path}")
      request = type.new(uri, "Authorization" => "Bearer #{@token}", "Content-Type" => "image/jpeg")
      request.body = body if body
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 30) { |http| http.request(request) }
    end
  end
end
