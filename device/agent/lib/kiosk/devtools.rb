# frozen_string_literal: true

require "json"
require "net/http"
require "kiosk/log"
require "kiosk/web_socket"

module Kiosk
  # A connection to Chromium over the DevTools protocol, on a loopback port.
  class DevTools
    class Error < StandardError; end

    ENDPOINT = URI("http://127.0.0.1:9222/json/version")

    def initialize(&on_event)
      @on_event = on_event
      @lock = Mutex.new
      @pending = {}
      @next_id = 0
      address = JSON.parse(Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, open_timeout: 2, read_timeout: 2) { |http| http.get(ENDPOINT.path).body })
      @socket = WebSocket.new(address.fetch("webSocketDebuggerUrl"))
      @version = address["Browser"]
      # Events are handled apart from replies: a handler may itself make calls,
      # and would otherwise wait for a reply that it was blocking.
      @events = Queue.new
      @threads = [ Thread.new { read_loop }, Thread.new { event_loop } ]
    end

    attr_reader :version

    def alive? = @threads.first.alive?

    def call(method, params = {}, session: nil, timeout: 10)
      reply = Queue.new
      id = @lock.synchronize { (@next_id += 1).tap { |number| @pending[number] = reply } }
      message = { id:, method:, params: }
      message[:sessionId] = session if session
      @socket.send_text(JSON.generate(message))
      watchdog = Thread.new { sleep(timeout) && reply << { "error" => { "message" => "timed out" } } }
      answer = reply.pop
      raise Error, "#{method}: #{answer.dig('error', 'message')}" if answer["error"]

      answer["result"]
    rescue WebSocket::Closed => e
      raise Error, "#{method}: #{e.message}"
    ensure
      watchdog&.kill
      @lock.synchronize { @pending.delete(id) }
    end

    def close
      @socket.close
      @threads.each(&:kill)
    end

    private

    def read_loop
      loop do
        message = JSON.parse(@socket.receive)
        if message["id"]
          @lock.synchronize { @pending[message["id"]] }&.push(message)
        else
          # The browser waits for an answer to these, which the event being
          # handled may itself be waiting for.
          message["method"] == "Fetch.requestPaused" ? Thread.new { announce(message) } : @events << message
        end
      end
    rescue WebSocket::Closed, IOError
      @lock.synchronize { @pending.each_value { |reply| reply << { "error" => { "message" => "browser closed" } } } }
    end

    def event_loop
      while (event = @events.pop)
        announce(event)
      end
    end

    def announce(event)
      Kiosk.attempt("Handling #{event['method']}") { @on_event.call(event["method"], event["params"], event["sessionId"]) }
    end
  end
end
