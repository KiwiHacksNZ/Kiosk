# frozen_string_literal: true

require "fileutils"
require "kiosk/log"
require "kiosk/usb_guard"
require "kiosk/virtual_keyboard"

module Kiosk
  # Turns input devices on and off, and knows when somebody last used one.
  #
  # A device is switched off in the kernel, through its `inhibited` attribute,
  # so nothing above it (compositor, browser or page) can receive a thing from
  # it. That takes effect at once, which is what makes panic immediate.
  class Inputs
    # Not for typing with, and logind is already told to ignore them.
    IGNORED = /Power Button|Sleep Button|Lid Switch|Video Bus|PC Speaker|PCBeep/i
    # While this exists, our udev rules keep pointing devices from the display.
    NO_POINTER = "/run/kiosk-no-pointer"
    # The same turn as the picture has, for the display to apply to each touch.
    TOUCH_ROTATION = "/run/kiosk-touch-rotation"
    TOUCH_MATRICES = { "90" => "0 -1 1 1 0 0", "180" => "-1 0 1 0 -1 1", "270" => "0 1 0 -1 0 1" }.freeze
    # Bytes in a kernel input_event on a 64-bit system.
    EVENT_SIZE = 24

    Device = Struct.new(:node, :name, :kind, :inhibit_path, keyword_init: true)

    def initialize(keyboard: VirtualKeyboard.new, usb: UsbGuard.new)
      @keyboard = keyboard
      @usb = usb
      @lock = Mutex.new
      @enabled = { touch: true, keyboard: true, pointer: true }
      @devices = {}
      @last_used = monotonic
      @readers = {}
    end

    attr_reader :last_used
    attr_accessor :on_change

    def idle_seconds = monotonic - @last_used

    def touch_activity = @last_used = monotonic

    def enable(touch:, keyboard:, pointer:)
      @lock.synchronize { @enabled = { touch:, keyboard:, pointer: } }
      scan
      Kiosk.attempt("Changing the cursor") { hide_cursor(!pointer) }
    end

    # Which way up touches are, to match System.rotate.
    def rotate(degrees)
      matrix = TOUCH_MATRICES[degrees]
      wanted = matrix && "LIBINPUT_CALIBRATION_MATRIX=\"#{matrix}\"\n"
      return if wanted == (File.read(TOUCH_ROTATION) if File.exist?(TOUCH_ROTATION))

      wanted ? File.write(TOUCH_ROTATION, wanted) : FileUtils.rm_f(TOUCH_ROTATION)
      announce(:touch)
    end

    def allow_usb(allowed) = @usb.allow(allowed)

    def block_shortcuts(shortcuts) = @keyboard.blocked = shortcuts

    def blocked_usb = @usb.blocked || []

    # Whether the cursor has come or gone since this was last asked.
    def cursor_changed? = @cursor_changed.tap { @cursor_changed = false }

    def disable_all = enable(touch: false, keyboard: false, pointer: false)

    def summary
      @lock.synchronize { @devices.values.map { |device| { name: device.name, kind: device.kind.to_s } } }.uniq
    end

    # Finds devices and puts each in the state it should be in. Called whenever
    # something is plugged in, so a new keyboard is switched off straight away.
    def scan
      @lock.synchronize do
        found = Dir["/dev/input/event*"].filter_map { |node| describe(node) }.to_h { |device| [ device.node, device ] }
        (@devices.keys - found.keys).each do |node|
          @readers.delete(node)&.close
          @keyboard.forget(node)
        end
        @devices = found
        @devices.each_value { |device| set(device, @enabled.fetch(device.kind) && @usb.permits?(device.inhibit_path)) }
        @devices.each_key { |node| @keyboard.forget(node) } unless @enabled[:keyboard]
      end
    end

    # Follows devices being plugged in and removed.
    def watch
      loop do
        IO.popen([ "udevadm", "monitor", "--udev", "--subsystem-match=input", "--subsystem-match=usb" ]) do |monitor|
          refresh
          monitor.each_line { |line| refresh if line.match?(/\AUDEV.*\b(add|remove|bind)\b/) }
        end
        sleep 2
      end
    end

    # Notes each touch, key press and pointer movement. Only the time is kept.
    def listen
      loop do
        readers = @lock.synchronize { open_readers }
        ready, = IO.select([ *readers.keys, @keyboard.io ], nil, nil, 1)
        ready&.each do |io|
          next show_lights if io == @keyboard.io

          data = io.read_nonblock(EVENT_SIZE * 64)
          @last_used = monotonic
          device = readers[io]
          @keyboard.feed(device.node, data) if device.kind == :keyboard
        rescue IO::WaitReadable
          next
        rescue IOError, SystemCallError
          @lock.synchronize { @readers.delete_if { |_, reader| reader == io } }
          io.close unless io.closed?
        end
      rescue IOError
        next
      end
    end

    # Exposed for tests.
    def self.classify(properties)
      if properties["ID_INPUT_TOUCHSCREEN"] || properties["ID_INPUT_TABLET"] then :touch
      elsif properties["ID_INPUT_TOUCHPAD"] then :pointer
      # Before mice: something that is both must have its keys filtered.
      elsif properties["ID_INPUT_KEYBOARD"] || properties["ID_INPUT_KEY"] then :keyboard
      elsif properties["ID_INPUT_MOUSE"] || properties["ID_INPUT_POINTINGSTICK"] then :pointer
      end
    end

    private

    # A device that is switched off is still there as far as the display knows, and
    # it would leave a cursor on the screen.
    def hide_cursor(hidden)
      return if File.exist?(NO_POINTER) == hidden

      hidden ? FileUtils.touch(NO_POINTER) : FileUtils.rm_f(NO_POINTER)
      @cursor_changed = true if announce(:pointer)
    end

    # Makes the display look at these devices afresh, through our udev rules.
    def announce(kind)
      paths = @lock.synchronize { @devices.values.select { |device| device.kind == kind } }.map { |device| "/sys/class/input/#{File.basename(device.node)}" }
      return if paths.empty?

      %w[remove add].each { |action| system("udevadm", "trigger", "--settle", "--action=#{action}", *paths) }
      # The switch belongs to the device, but make sure of it.
      scan
      true
    end

    def refresh
      before = [ summary, blocked_usb ]
      @usb.sweep
      scan
      on_change&.call unless before == [ summary, blocked_usb ]
    end

    def show_lights
      data = @keyboard.lights or return
      @lock.synchronize { @readers.select { |node, _| @devices[node]&.kind == :keyboard }.values }.each do |io|
        io.write_nonblock(data)
      rescue IOError, SystemCallError
        next
      end
    end

    def describe(node)
      base = "/sys/class/input/#{File.basename(node)}/device"
      return if File.realpath(base).start_with?("/sys/devices/virtual/input/") # Our own.

      name = File.read("#{base}/name").strip
      return if name.match?(IGNORED)

      output = IO.popen([ "udevadm", "info", "--query=property", "--name=#{node}" ], err: File::NULL, &:read)
      kind = self.class.classify(output.lines(chomp: true).to_h { |line| line.split("=", 2) }) or return
      Device.new(node:, name:, kind:, inhibit_path: "#{base}/inhibited")
    rescue SystemCallError
      nil # Unplugged while we were looking at it.
    end

    def set(device, enabled)
      wanted = enabled ? "0" : "1"
      return if File.read(device.inhibit_path).strip == wanted

      File.write(device.inhibit_path, wanted)
    rescue SystemCallError => e
      Kiosk.log "Could not switch #{device.name}: #{e.message}"
    end

    def open_readers
      @devices.each_value.filter_map do |device|
        @readers[device.node] ||= File.open(device.node, (device.kind == :keyboard ? File::RDWR : File::RDONLY) | File::NONBLOCK).tap { |io| io.sync = true }
        [ @readers[device.node], device ] unless @readers[device.node].closed?
      rescue SystemCallError
        next
      end.to_h
    end

    def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
