# frozen_string_literal: true

require "kiosk/key_filter"

module Kiosk
  # The only keyboard the browser can hear. A udev rule hides every real one
  # from the display, and the agent repeats their keys here once filtered. If
  # the agent stops, so does typing: it never falls back to unfiltered.
  class VirtualKeyboard
    NAME = "Kiosk keyboard"
    EV_SYN, EV_KEY, EV_LED = 0, 1, 17
    SYN_DROPPED = 3
    EVENT = "qqSSl"
    # From linux/uinput.h
    SET_EVENT, SET_KEY, SET_LED, SETUP, CREATE = 0x40045564, 0x40045565, 0x40045569, 0x405c5503, 0x5501

    attr_reader :io

    def initialize
      @lock = Mutex.new
      @filter = KeyFilter.new
      system("modprobe", "uinput")
      @io = File.open("/dev/uinput", File::RDWR | File::NONBLOCK)
      @io.sync = true
      [ EV_KEY, EV_LED ].each { |type| @io.ioctl(SET_EVENT, type) }
      KeyFilter::ORDINARY.each { |code| @io.ioctl(SET_KEY, code) }
      (0..2).each { |light| @io.ioctl(SET_LED, light) }
      @io.ioctl(SETUP, [ 0x06, 0, 0, 1, NAME, 0 ].pack("SSSSa80L"))
      @io.ioctl(CREATE, 0)
    end

    def blocked=(shortcuts)
      @lock.synchronize { @filter.blocked = shortcuts }
    end

    # Raw events read from a real keyboard.
    def feed(source, data)
      @lock.synchronize do
        data.unpack(EVENT * (data.bytesize / Inputs::EVENT_SIZE)).each_slice(5) do |_, _, type, code, value|
          if type == EV_KEY && value < 2 then emit(@filter.handle(source, code, value == 1))
          elsif type == EV_SYN && code == SYN_DROPPED then emit(@filter.forget(source))
          end
        end
      end
    end

    def forget(source) = @lock.synchronize { emit(@filter.forget(source)) }

    # Caps Lock and so on, as events ready to write to the real keyboards.
    def lights
      data = @io.read_nonblock(Inputs::EVENT_SIZE * 16)
      changes = data.unpack(EVENT * (data.bytesize / Inputs::EVENT_SIZE)).each_slice(5).select { |event| event[2] == EV_LED }
      [ *changes, [ 0, 0, EV_SYN, 0, 0 ] ].map { |event| event.pack(EVENT) }.join unless changes.empty?
    rescue IO::WaitReadable
      nil
    end

    private

    def emit(changes)
      return if changes.empty?

      # Each change on its own, so that a release is seen before what follows it.
      @io.write(changes.map { |code, value| [ 0, 0, EV_KEY, code, value ].pack(EVENT) + [ 0, 0, EV_SYN, 0, 0 ].pack(EVENT) }.join)
    end
  end
end
