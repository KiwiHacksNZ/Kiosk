# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"

# Runs one step of the installer on a folder in place of /etc.
RSpec.describe "Handing Wi-Fi to NetworkManager" do
  step = File.read(File.expand_path("../install.sh", __dir__))[/^move_wifi\(\) \{.*?^\}$/m]
  lo = "auto lo\niface lo inet loopback\n"

  around { |example| Dir.mktmpdir { |folder| @etc = folder and example.run } }

  def interfaces = "#{@etc}/network/interfaces"
  def saved = "#{@etc}/NetworkManager/system-connections/kiosk-wifi.nmconnection"

  define_method(:move) do |text, nmcli: 'printf "%s\n" "$@"'|
    FileUtils.mkdir_p([ File.dirname(interfaces), File.dirname(saved) ])
    File.write(interfaces, text)
    script = "set -Eeuo pipefail\nsystemctl() { :; }\nnmcli() { #{nmcli}; }\n#{step.gsub('/etc/', "#{@etc}/")}\nmove_wifi"
    output, status = Open3.capture2e("bash", "-c", script)
    expect(status).to be_success, output
    expect(output).not_to match(/^grep|^sed/)
    output
  end

  it "moves the network that Debian was installed with, and keeps the old file" do
    before = "#{lo}\nallow-hotplug wlp1s0\niface wlp1s0 inet dhcp\n\twpa-ssid My Wifi#\n\twpa-psk  pass word1\n"
    move(before)
    expect(File.readlines(saved, chomp: true)).to include("My Wifi#", "wpa-psk", "pass word1")
    expect(File.stat(saved).mode & 0o777).to eq 0o600
    expect(File.read(interfaces)).to eq lo
    expect(File.read("#{interfaces}.before-kiosk")).to eq before
    move(lo)
    expect(File.read("#{interfaces}.before-kiosk")).to eq before
  end

  it "moves an open network" do
    move("#{lo}iface wlan0 inet dhcp\n\twireless-essid Guest\n")
    expect(File.readlines(saved, chomp: true)).to include("Guest")
    expect(File.read(saved)).not_to include "wpa-psk"
    expect(File.read(interfaces)).to eq lo
  end

  it "needs no Wi-Fi for a cable" do
    move("#{lo}iface enp1s0 inet dhcp\n")
    expect(File.read(interfaces)).to eq lo
    expect(File).not_to exist(saved)
  end

  it "leaves alone what it could not move, so the network still works" do
    [ "iface wlan0 inet dhcp\n\twpa-conf /etc/wpa.conf\n", "iface wlan0 inet dhcp\n\twireless-essid Old\n\twireless-key s:abcde\n",
      "iface eth0 inet static\n\taddress 10.0.0.2\n" ].each do |text|
      expect(move(text)).to include "alone"
      expect(File.read(interfaces)).to eq text
    end
    text = "iface wlan0 inet dhcp\n\twpa-ssid Home\n\twpa-psk short\n"
    expect(move(text, nmcli: "return 1")).to include "alone"
    expect(File.read(interfaces)).to eq text
    expect(File).not_to exist(saved)
  end
end
