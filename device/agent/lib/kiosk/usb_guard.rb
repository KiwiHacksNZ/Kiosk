# frozen_string_literal: true

require "fileutils"
require "json"
require "kiosk/log"

module Kiosk
  # Keeps plugged-in keyboards and mice, and things pretending to be them, from
  # working at all.
  #
  # The kernel is told to give nothing new on USB a driver until it is approved,
  # so there is no moment in which a device could type. Whatever is not an input
  # device is approved at once; input devices only if they are part of the
  # machine, or were its touchscreen when the kiosk was set up.
  class UsbGuard
    DEVICES = "/sys/bus/usb/devices"
    TOUCHSCREENS = "/var/lib/kiosk/usb-touchscreens.json"
    HID = "03"

    # Run by the installer.
    def self.learn(inputs = Dir["/sys/class/input/event*"])
      found = inputs.filter_map do |path|
        device = owner(path) or next
        properties = IO.popen([ "udevadm", "info", "--query=property", "--path=#{path}" ], err: File::NULL, &:read)
        identity(device) if properties.include?("ID_INPUT_TOUCHSCREEN=1")
      end
      FileUtils.mkdir_p(File.dirname(TOUCHSCREENS))
      File.write(TOUCHSCREENS, JSON.generate(found.uniq))
    end

    # The USB device something in /sys belongs to, if it is on USB.
    def self.owner(path)
      path = File.realpath(path)
      path = File.dirname(path) until path == "/" || File.exist?("#{path}/idVendor")
      path unless path == "/"
    rescue SystemCallError
      nil
    end

    # Which socket it is in as well as what it says it is.
    def self.identity(device) = [ File.basename(device), read("#{device}/idVendor"), read("#{device}/idProduct") ].join(" ")

    def self.read(path)
      File.read(path).scrub.strip
    rescue SystemCallError
      nil
    end

    def initialize(root: DEVICES)
      @root = root
      @allowed = false
      @touchscreens = JSON.parse(self.class.read(TOUCHSCREENS) || "[]")
    end

    attr_reader :blocked

    def allow(allowed)
      @allowed = allowed
      sweep
    end

    # Puts every USB device in the state it should be in.
    def sweep
      Dir["#{@root}/usb*/interface_authorized_default"].each { |path| write(path, "0") }
      blocked, approved = [], []
      Dir["#{@root}/*:*"].each do |interface|
        device = self.class.owner(interface) or next
        wanted = self.class.read("#{interface}/bInterfaceClass") != HID || permitted?(device)
        blocked << (self.class.read("#{device}/product") || "Unnamed device") unless wanted
        next if self.class.read("#{interface}/authorized") == (wanted ? "1" : "0")

        write("#{interface}/authorized", wanted ? "1" : "0")
        approved << File.basename(interface) if wanted
      end
      # Only once all are approved: a camera's driver needs several of them.
      approved.each { |name| write("#{File.dirname(@root)}/drivers_probe", name) }
      @blocked = blocked.uniq
    end

    # For an input device that got a driver some other way.
    def permits?(path) = (device = self.class.owner(path)).nil? || permitted?(device)

    private

    def permitted?(device)
      @allowed || self.class.read("#{device}/removable") == "fixed" || @touchscreens.include?(self.class.identity(device))
    end

    def write(path, value)
      File.write(path, value)
    rescue SystemCallError => e
      Kiosk.log "USB: #{path}: #{e.message}"
    end
  end
end
