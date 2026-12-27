# frozen_string_literal: true

require "openssl"
require "securerandom"
require "socket"
require "uri"

module Kiosk
  # A small WebSocket client (RFC 6455). Text messages only, which is all that
  # Action Cable and Chromium's DevTools use.
  class WebSocket
    class Closed < StandardError; end

    GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    MAX_MESSAGE = 64 * 1024 * 1024

    def initialize(url, headers: {}, timeout: 15)
      @uri = URI(url)
      @write_lock = Mutex.new
      @buffer = +"".b
      connect(timeout)
      handshake(headers, timeout)
    end

    def send_text(text) = write_frame(0x1, text.b)

    # The next text message. Raises Closed when the other end goes away, or when
    # nothing at all has arrived for `timeout` seconds.
    def receive(timeout: nil)
      message = +"".b
      loop do
        final, opcode, payload = read_frame(timeout)
        case opcode
        when 0x0, 0x1, 0x2
          message << payload
          raise Closed, "message too large" if message.bytesize > MAX_MESSAGE
          return message.force_encoding(Encoding::UTF_8) if final
        when 0x8 then raise Closed, "closed by the other end"
        when 0x9 then write_frame(0xA, payload)
        end
      end
    end

    def close
      @socket&.close
    rescue IOError, SystemCallError
      nil
    end

    private

    def secure? = @uri.scheme == "wss"

    def connect(timeout)
      port = @uri.port || (secure? ? 443 : 80)
      tcp = Socket.tcp(@uri.host, port, connect_timeout: timeout)
      tcp.setsockopt(Socket::IPPROTO_TCP, Socket::TCP_NODELAY, 1)
      tcp.setsockopt(Socket::SOL_SOCKET, Socket::SO_KEEPALIVE, 1)
      return @socket = tcp unless secure?

      context = OpenSSL::SSL::SSLContext.new
      context.set_params(verify_mode: OpenSSL::SSL::VERIFY_PEER)
      context.alpn_protocols = [ "http/1.1" ]
      @socket = OpenSSL::SSL::SSLSocket.new(tcp, context)
      @socket.sync_close = true
      @socket.hostname = @uri.host
      deadline = now + timeout
      begin
        @socket.connect_nonblock
      rescue IO::WaitReadable
        wait(:read, deadline) && retry
      rescue IO::WaitWritable
        wait(:write, deadline) && retry
      end
      @socket.post_connection_check(@uri.host)
    end

    def handshake(headers, timeout)
      key = SecureRandom.base64(16)
      default_port = secure? ? 443 : 80
      host = @uri.port == default_port ? @uri.host : "#{@uri.host}:#{@uri.port}"
      lines = [ "GET #{@uri.request_uri} HTTP/1.1", "Host: #{host}", "Upgrade: websocket", "Connection: Upgrade",
        "Sec-WebSocket-Key: #{key}", "Sec-WebSocket-Version: 13", *headers.map { |name, value| "#{name}: #{value}" } ]
      write("#{lines.join("\r\n")}\r\n\r\n")

      deadline = now + timeout
      fill(deadline) until (finish = @buffer.index("\r\n\r\n"))
      response = @buffer.slice!(0, finish + 4)
      status = response[/\AHTTP\/1\.1 (\d+)/, 1]
      raise Closed, "server answered #{status || 'something other than HTTP'}" unless status == "101"

      expected = [ OpenSSL::Digest::SHA1.digest(key + GUID) ].pack("m0")
      raise Closed, "bad handshake" unless response[/^sec-websocket-accept:\s*(\S+)/i, 1] == expected
    end

    def read_frame(timeout)
      deadline = timeout && now + timeout
      first, second = read(2, deadline).unpack("CC")
      # Either a length, or 126 or 127 to say that a longer one follows. The
      # longer one can itself be 127, so it must not be looked at again.
      length = case second & 0x7F
      when 126 then read(2, deadline).unpack1("n")
      when 127 then read(8, deadline).unpack1("Q>")
      else second & 0x7F
      end
      raise Closed, "frame too large" if length > MAX_MESSAGE

      [ first[7] == 1, first & 0x0F, read(length, deadline) ]
    end

    def write_frame(opcode, payload)
      length = payload.bytesize
      header = [ 0x80 | opcode ].pack("C")
      header << if length < 126 then [ 0x80 | length ].pack("C")
      elsif length < 65_536 then [ 0x80 | 126, length ].pack("Cn")
      else [ 0x80 | 127, length ].pack("CQ>")
      end
      mask = SecureRandom.random_bytes(4)
      write(header << mask << apply_mask(payload, mask))
    end

    def apply_mask(payload, mask)
      return payload if payload.empty?

      padded = payload + ("\0".b * (-payload.bytesize % 4))
      word = mask.unpack1("N")
      padded.unpack("N*").map! { |value| value ^ word }.pack("N*").byteslice(0, payload.bytesize)
    end

    def write(data)
      @write_lock.synchronize { @socket.write(data) }
    rescue IOError, SystemCallError, OpenSSL::SSL::SSLError => e
      raise Closed, e.message
    end

    def read(count, deadline)
      fill(deadline) while @buffer.bytesize < count
      @buffer.slice!(0, count)
    end

    def fill(deadline)
      chunk = @socket.read_nonblock(65_536)
      @buffer << chunk
    rescue IO::WaitReadable
      wait(:read, deadline) && retry
    rescue IO::WaitWritable
      wait(:write, deadline) && retry
    rescue IOError, SystemCallError, OpenSSL::SSL::SSLError => e
      raise Closed, e.message
    end

    def wait(direction, deadline)
      remaining = deadline && [ deadline - now, 0 ].max
      io = @socket.to_io
      ready = direction == :read ? io.wait_readable(remaining) : io.wait_writable(remaining)
      ready || raise(Closed, "timed out")
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
