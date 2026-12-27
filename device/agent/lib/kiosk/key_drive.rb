# frozen_string_literal: true

require "open3"
require "openssl"
require "securerandom"
require "kiosk/log"
require "kiosk/usb_guard"

module Kiosk
  # Notices USB drives, and reads staff keys from the top folder of each.
  class KeyDrive
    BLOCKS = "/sys/class/block"
    # The drive is a stranger's until proven otherwise. It is mounted read-only,
    # where nothing else can see it, for as long as it takes to read one file.
    READ = <<~SH
      mount -o ro,nosuid,nodev,noexec -t vfat,exfat "$1" /mnt || exit 0
      for file in /mnt/kiosk*.key; do [ -f "$file" ] && head -c 2000 "$file" && printf '\\0'; done
      true
    SH

    # Which of the kiosk's public keys these files are the other half of.
    def self.match(files, keys, now: Time.now.to_i)
      files.each do |file|
        private_key = OpenSSL::PKey.read(file, "") # An empty password, so it never asks for one.
        challenge = SecureRandom.random_bytes(32)
        signature = private_key.sign(nil, challenge)
        found = keys.find do |key|
          (key["expires_at"].nil? || key["expires_at"] > now) &&
            OpenSSL::PKey.read(key["public_key"]).verify(nil, signature, challenge)
        end
        return found if found
      rescue OpenSSL::PKey::PKeyError, ArgumentError
        next
      end
      nil
    end

    def initialize
      @known = {}
    end

    # Yields :inserted with the key files on a new drive that has any, and
    # :removed when that drive goes.
    def check
      present = drives
      (@known.keys - present).each { |drive| yield :removed, drive, nil if @known.delete(drive) == :key }
      (present - @known.keys).each do |drive|
        files = read(drive.first)
        @known[drive] = files.any? ? :key : :other
        yield :inserted, drive, files if files.any?
      end
    end

    private

    # Each with a number the kernel never reuses, so a quick swap is noticed.
    def drives
      Dir["#{BLOCKS}/sd*"].filter_map do |path|
        next unless UsbGuard.owner(path) && UsbGuard.read("#{path}/size").to_i.positive?

        disk = File.exist?("#{path}/partition") ? File.dirname(File.realpath(path)) : path
        [ File.basename(path), UsbGuard.read("#{disk}/diskseq") ]
      rescue SystemCallError
        next
      end
    end

    def read(name)
      output, = Open3.capture2("timeout", "10", "unshare", "--mount", "sh", "-c", READ, "sh", "/dev/#{name}", err: File::NULL)
      output.split("\0").reject(&:empty?).first(5)
    end
  end
end
