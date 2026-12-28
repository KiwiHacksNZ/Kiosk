# frozen_string_literal: true

require "etc"
require "json"
require "open3"
require "socket"
require "kiosk/log"

module Kiosk
  # The machine itself: display, sound, power, network and what it is made of.
  module System
    TERMINAL = "kiosk-terminal.service"

    module_function

    # --- display -----------------------------------------------------------

    def brightness=(percent)
      backlights.each do |path|
        maximum = read_number("#{path}/max_brightness") or next
        write("#{path}/brightness", [ (maximum * percent / 100.0).round, 1 ].max)
      end
    end

    # Turns the panel's light off rather than blanking the picture, because the
    # light is what uses the power.
    def display_on=(on)
      backlights.each { |path| write("#{path}/bl_power", on ? 0 : 4) }
    end

    def backlights = Dir["/sys/class/backlight/*"]

    # Turns the picture on every screen. The display forgets this when it restarts.
    # Returns whether it worked.
    def rotate(degrees)
      display = display_socket or return false
      listed, status = Open3.capture2({ "WAYLAND_DISPLAY" => display }, "wlr-randr")
      screens = listed.lines.grep(/^\S/).map { |line| line.split.first }
      status.success? && screens.any? && screens.all? do |name|
        system({ "WAYLAND_DISPLAY" => display }, "wlr-randr", "--output", name, "--transform", degrees == "0" ? "normal" : degrees)
      end
    rescue SystemCallError
      false # Not installed.
    end

    def display_socket = Dir["/run/user/#{Process::UID.from_name('kiosk')}/wayland-*"].reject { |path| path.end_with?(".lock") }.min

    # A root shell over the browser, until somebody leaves it or close_terminal.
    # Runs apart from the agent, which has less memory and cannot see /root, but
    # never outlives it: nothing else would close it when the key comes out.
    def run_terminal
      system("systemd-run", "--unit=#{TERMINAL}", "--quiet", "--collect", "--wait",
        "--property=BindsTo=kiosk-agent.service", "--property=After=kiosk-agent.service", "--property=KillSignal=SIGKILL",
        "--property=WorkingDirectory=/root", "--setenv=HOME=/root", "--setenv=USER=root", "--setenv=SHELL=/bin/bash",
        "--setenv=LANG=C.UTF-8", "--setenv=WAYLAND_DISPLAY=#{display_socket}",
        "/usr/bin/foot", "--config=/dev/null", "--term=xterm-256color", "--fullscreen", "--override=font=Noto Sans Mono:size=13",
        "/bin/bash", "--login")
    end

    def close_terminal = system("systemctl", "stop", TERMINAL, err: File::NULL)

    # --- sound -------------------------------------------------------------

    def set_sound(speakers:, microphone:, volume:)
      ok = audio("set-volume", "@DEFAULT_AUDIO_SINK@", "#{volume}%")
      audio("set-mute", "@DEFAULT_AUDIO_SINK@", speakers ? "0" : "1")
      audio("set-mute", "@DEFAULT_AUDIO_SOURCE@", microphone ? "0" : "1")
      ok
    end

    def audio(*arguments)
      uid = Process::UID.from_name("kiosk")
      system("runuser", "-u", "kiosk", "--", "env", "XDG_RUNTIME_DIR=/run/user/#{uid}", "wpctl", *arguments,
        out: File::NULL, err: File::NULL)
    end

    # --- power -------------------------------------------------------------

    def low_power=(enabled)
      profile = enabled ? "power" : "balance_performance"
      Dir["/sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference"].each { |path| write(path, profile) }
      governors = read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors").to_s.split
      # "powersave" on older drivers means the lowest clock at all times, which
      # is slow and, because work takes longer, no saving. schedutil idles as well.
      governor = ([ "schedutil", "powersave" ] & governors).first
      Dir["/sys/devices/system/cpu/cpu*/cpufreq/scaling_governor"].each { |path| write(path, governor) } if governor
      write("/sys/module/pcie_aspm/parameters/policy", enabled ? "powersupersave" : "default")
      write("/sys/module/snd_hda_intel/parameters/power_save", enabled ? 1 : 0)
      wireless_interfaces.each { |name| system("iw", "dev", name, "set", "power_save", enabled ? "on" : "off", out: File::NULL, err: File::NULL) }
    end

    def reboot = system("systemctl", "reboot")

    def poweroff = system("systemctl", "poweroff")

    # --- network -----------------------------------------------------------

    def wireless_interfaces = Dir["/sys/class/net/*/wireless"].map { |path| path.split("/")[-2] }

    def wifi_networks
      output, listed = nmcli("--terse", "--escape", "no", "--fields", "IN-USE,SIGNAL,SECURITY,SSID", "device", "wifi", "list", "--rescan", "yes")
      return [] unless listed

      # One name can come from several transmitters. The one in use speaks for it.
      output.lines(chomp: true).filter_map do |line|
        in_use, signal, security, ssid = line.split(":", 4)
        { ssid:, signal: signal.to_i, secured: !security.to_s.empty?, connected: in_use == "*" } unless ssid.to_s.empty?
      end.sort_by { |network| [ network[:connected] ? 0 : 1, -network[:signal] ] }.uniq { |network| network[:ssid] }
    end

    # Returns what went wrong, if anything did.
    #
    # `nmcli device wifi connect` cannot give a new password to a network it already
    # knows, even one that was only mistyped before. So this saves a new connection,
    # and keeps it in place of the old one only if it works.
    def join_wifi(ssid, password)
      return nmcli("--wait", "30", "device", "wifi", "connect", ssid).then { |output, joined| joined ? nil : wifi_error(output) } if password.empty?

      output, saved = nmcli("connection", "add", "type", "wifi", "con-name", ssid, "ssid", ssid,
        "wifi-sec.key-mgmt", wifi_key_type(ssid), "wifi-sec.psk", password)
      id = output[/\h{8}(-\h{4}){3}-\h{12}/]
      return "That is not a Wi-Fi password. They have at least 8 characters." unless saved && id

      output, joined = nmcli("--wait", "30", "connection", "up", "uuid", id)
      forget_wifi(joined ? wifi_connections(ssid) - [ id ] : [ id ])
      wifi_error(output) unless joined
    end

    def nmcli(*arguments)
      output, status = Open3.capture2e("nmcli", *arguments)
      [ output, status.success? ]
    end

    # Networks that also take WPA2 are joined that way, which more adapters can do.
    def wifi_key_type(ssid)
      output, = nmcli("--terse", "--escape", "no", "--fields", "SECURITY,SSID", "device", "wifi", "list", "--rescan", "no")
      kinds = output.lines(chomp: true).map { |line| line.split(":", 2) }.select { |_, name| name == ssid }.map(&:first)
      kinds.any? && kinds.all? { |kind| kind.split == [ "WPA3" ] } ? "sae" : "wpa-psk"
    end

    def wifi_connections(ssid)
      output, = nmcli("--terse", "--fields", "UUID,TYPE", "connection", "show")
      output.lines(chomp: true).filter_map { |line| line.delete_suffix(":802-11-wireless") if line.end_with?(":802-11-wireless") }
        .select { |id| nmcli("--escape", "no", "--get-values", "802-11-wireless.ssid", "connection", "show", "uuid", id).first.chomp == ssid }
    end

    def forget_wifi(ids) = ids.each { |id| nmcli("connection", "delete", "uuid", id) }

    def wifi_error(output)
      return "Could not join. Check the password." if output.match?(/secrets were required|password.*not given/i)

      output[/Error: (.+)/, 1] || "Could not connect."
    end

    # --- reporting ---------------------------------------------------------

    def telemetry
      memory = File.read("/proc/meminfo").scan(/^(MemTotal|MemAvailable):\s+(\d+)/).to_h { |key, value| [ key, value.to_f ] }
      disk = Open3.capture2("df", "--output=pcent", "/").first[/(\d+)%/, 1]&.to_i
      temperature = Dir["/sys/class/thermal/thermal_zone*/temp"].filter_map { |path| read_number(path) }.max
      ssid, signal = wifi_status
      {
        **battery,
        temperature: temperature && (temperature / 1000.0).round,
        uptime: File.read("/proc/uptime").to_f.round,
        memory_used: (100 * (1 - memory["MemAvailable"] / memory["MemTotal"])).round,
        disk_used: disk, wifi_ssid: ssid, wifi_signal: signal, ip: address
      }
    end

    # Batteries count either energy or charge. Everything here becomes watts and
    # watt-hours. The time is a guess from what is being used this moment.
    def battery(root = "/sys/class/power_supply")
      path = Dir["#{root}/*"].find { |supply| read("#{supply}/type") == "Battery" && read("#{supply}/scope") != "Device" }
      return { battery: nil, charging: nil } unless path

      volts = read_number("#{path}/voltage_now").to_f / 1e6
      measure = lambda do |energy, charge|
        (value = read_number("#{path}/#{energy}")) ? value / 1e6 : read_number("#{path}/#{charge}")&.then { |amps| amps / 1e6 * volts }
      end
      watts = measure.call("power_now", "current_now")&.abs
      left, full = measure.call("energy_now", "charge_now"), measure.call("energy_full", "charge_full")
      status = read("#{path}/status")
      to_go = { "Discharging" => left, "Charging" => left && full && full - left }[status]
      { battery: read_number("#{path}/capacity"), charging: status != "Discharging", battery_watts: watts&.round(1),
        battery_minutes: ((to_go / watts * 60).round if to_go&.positive? && watts.to_f > 0.1) }
    end

    def wifi_status
      name = wireless_interfaces.first or return
      output, = Open3.capture2e("iw", "dev", name, "link")
      ssid = output[/^\s*SSID: (.+)$/, 1]
      level = output[/^\s*signal: (-?\d+)/, 1]&.to_i
      [ ssid, level && (2 * (level + 100)).clamp(0, 100) ]
    end

    # The address used to reach the internet. Opening a UDP socket this way
    # picks a route without sending anything.
    def address
      UDPSocket.open { |socket| socket.connect("1.1.1.1", 53) && socket.addr.last }
    rescue SystemCallError
      nil
    end

    def hardware
      release = File.read("/etc/os-release").scan(/^(\w+)="?([^"\n]*)"?$/).to_h
      drivers = Kiosk.attempt("Reading the driver report") { JSON.parse(read("/var/lib/kiosk/drivers.json") || "null") }
      {
        model: [ dmi("sys_vendor"), dmi("product_version") || dmi("product_name") ].compact.join(" "),
        product: dmi("product_name"), bios: dmi("bios_version"),
        cpu: File.read("/proc/cpuinfo")[/^model name\s*:\s*(.+)$/, 1],
        memory_mb: File.read("/proc/meminfo")[/MemTotal:\s+(\d+)/, 1].to_i / 1024,
        os: release["PRETTY_NAME"], kernel: Etc.uname[:release],
        cameras:, dimmable: backlights.any?,
        drivers:
      }
    end

    # Named as Chromium names them, with the USB numbers, because two cameras in
    # one machine are often both called "Integrated Camera".
    def cameras(root = "/sys/class/video4linux") = camera_nodes(root).values.uniq

    def camera_nodes(root = "/sys/class/video4linux")
      Dir["#{root}/*/name"].sort.filter_map do |path|
        name = read(path) or next
        folder = File.dirname(path)
        usb = %w[idVendor idProduct].map { |id| read("#{folder}/device/../#{id}") }
        [ File.basename(folder), usb.all? ? "#{name} (#{usb.join(':')})" : name ]
      end.to_h
    end

    # Takes these cameras away from everyone but root, so that the browser cannot
    # open them or even see them. Returns whether that changed anything.
    def block_cameras(names, nodes: camera_nodes, dev: "/dev")
      nodes.map do |node, name|
        mode = names.include?(name) ? 0o600 : 0o660
        path = "#{dev}/#{node}"
        found = File.stat(path)
        # A new camera is root's alone until udev has seen to it, a moment later.
        # Nothing else can open it before then, so nothing has changed.
        next false if found.gid.zero? || found.mode & 0o777 == mode

        File.chmod(mode, path)
        true
      rescue SystemCallError
        false # Unplugged while we were looking at it.
      end.any?
    end

    def dmi(name)
      value = read("/sys/class/dmi/id/#{name}")
      value unless value.nil? || value.empty? || value.match?(/to be filled|default string|not specified/i)
    end

    def read(path)
      File.read(path).scrub.strip
    rescue SystemCallError
      nil
    end

    def read_number(path) = read(path)&.then { |value| Integer(value, 10, exception: false) }

    # Hardware differs. A file that is missing or refuses is not an error.
    def write(path, value)
      File.write(path, value.to_s)
    rescue SystemCallError
      nil
    end
  end
end
