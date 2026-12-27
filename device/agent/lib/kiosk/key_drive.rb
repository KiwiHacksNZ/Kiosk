# frozen_string_literal: true

require "open3"
require "openssl"
require "securerandom"
require "kiosk/log"
require "kiosk/usb_guard"

module Kiosk
  # Notices USB drives, reads staff keys from the top folder of each, and puts a
  # new one there when the dashboard asks.
  class KeyDrive
    BLOCKS = "/sys/class/block"
    # The drive is a stranger's until proven otherwise. It is mounted read-only,
    # where nothing else can see it, for as long as it takes to read one file.
    READ = <<~SH
      mount -o ro,nosuid,nodev,noexec -t vfat,exfat "$1" /mnt || exit 3
      for file in /mnt/kiosk*.key; do [ -f "$file" ] && head -c 2000 "$file" && printf '\\0'; done
      true
    SH
    # Only ever adds a file. Under noclobber the shell will not open one that is
    # already there, so nothing on the drive can be replaced.
    WRITE = <<~SH
      mount -o rw,nosuid,nodev,noexec -t vfat,exfat "$1" /mnt || exit 3
      count=0
      for file in /mnt/kiosk*.key; do [ -f "$file" ] && count=$((count + 1)); done
      [ "$count" -lt #{MOST = 5} ] || exit 4
      for name in kiosk.key kiosk-2.key kiosk-3.key kiosk-4.key kiosk-5.key kiosk-6.key; do
        [ -e "/mnt/$name" ] && continue
        set -C
        true > "/mnt/$name" || exit 5
        set +C
        cat > "/mnt/$name" && sync "/mnt/$name" || { rm -f "/mnt/$name"; exit 6; }
        umount /mnt || exit 6
        echo "$name"
        exit 0
      done
      exit 4
    SH
    PROBLEMS = {
      3 => "The drive could not be opened. It may have been taken out.",
      4 => "The drive already has #{MOST} kiosk keys, and none were changed. Delete some that are no longer used.",
      5 => "The drive cannot be written to. It may be locked or damaged.",
      6 => "The key did not fit on the drive, or the drive was taken out."
    }.freeze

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
      @lock = Mutex.new
    end

    # Makes a key on this drive and returns its public half and the file's name.
    # The private half is on the drive and nowhere else.
    def write(id)
      @lock.synchronize do
        drive = @known.keys.find { |known| known.join("-") == id && @known[known] != :unreadable }
        raise PROBLEMS[3] unless drive && drives.include?(drive)

        pair = OpenSSL::PKey.generate_key("ED25519")
        name, status = Open3.capture2(*in_private(WRITE, drive.first, seconds: 30), stdin_data: pair.private_to_pem, err: File::NULL)
        raise PROBLEMS.fetch(status.exitstatus, "The drive took too long to answer.") unless status.success?
        # Read back from the drive itself, now that it has been let go of.
        raise "The drive did not keep the key. Try another." unless read(drive.first)&.include?(pair.private_to_pem)

        [ pair.public_to_pem, name.strip ]
      end
    end

    # The drives that a key could be written to, for somebody to choose from.
    def list
      @known.reject { |_, kind| kind == :unreadable }.keys.map { |drive| { id: drive.join("-"), name: describe(drive.first) } }
    end

    # Yields :inserted with the key files on a new drive that has any, and
    # :removed when that drive goes.
    def check(&) = @lock.synchronize { look(&) }

    private

    def look
      present = drives
      (@known.keys - present).each { |drive| yield :removed, drive, nil if @known.delete(drive) == :key }
      (present - @known.keys).each do |drive|
        files = read(drive.first)
        @known[drive] = files.nil? ? :unreadable : files.any? ? :key : :other
        yield :inserted, drive, files if files&.any?
      end
    end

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

    # Nothing if it could not be opened, such as when it is formatted for a Mac.
    def read(name)
      output, status = Open3.capture2(*in_private(READ, name), err: File::NULL)
      output.split("\0").reject(&:empty?).first(MOST) if status.success?
    end

    def in_private(script, name, seconds: 10) = [ "timeout", seconds.to_s, "unshare", "--mount", "sh", "-c", script, "sh", "/dev/#{name}" ]

    def describe(name)
      path = File.realpath("#{BLOCKS}/#{name}")
      disk = File.exist?("#{path}/partition") ? File.dirname(path) : path
      size = UsbGuard.read("#{path}/size").to_i * 512
      maker = %w[vendor model].filter_map { |part| UsbGuard.read("#{disk}/device/#{part}") }.join(" ").squeeze(" ").strip[0, 40]
      "#{maker.empty? ? 'USB drive' : maker}, #{size >= 1e9 ? "#{(size / 1e9).round} GB" : "#{(size / 1e6).round} MB"}"
    rescue SystemCallError
      "USB drive"
    end
  end
end
