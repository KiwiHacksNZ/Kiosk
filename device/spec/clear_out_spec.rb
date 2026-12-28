# frozen_string_literal: true

require "open3"
require "tmpdir"

# Runs one step of the installer against a made-up list of packages.
RSpec.describe "Removing a desktop" do
  script = File.read(File.expand_path("../install.sh", __dir__))
  steps = script[/^owners\(\).*?(?=^install_agent\(\))/m]

  def clear_out(steps, chosen:, manual:)
    Dir.mktmpdir do |folder|
      File.write("#{folder}/chosen", "#{chosen.join("\n")}\n")
      stubs = <<~SH
        set -Eeuo pipefail
        PACKAGES=(chromium foot) CHOSEN=#{folder}/chosen
        dpkg() { case "$*" in
          *applications*) printf 'diversion by dash from: /x\\nfirefox-esr, gnome-shell: /a.desktop\\nchromium: /b.desktop\\n' ;;
          *xsessions*) echo 'gnome-shell: /c.desktop' ;;
          *) return 1 ;; esac; }
        dpkg-query() { [ "$*" != "${*%task-*}" ] && return 1
          printf 'ii  %s\\n' chromium foot firmware-iwlwifi linux-image-amd64 linux-image-6.12.1-amd64
          [ "${*: -1}" != '*' ] || printf 'ii  %s\\n' tailscale firefox-esr; }
        apt-get() { echo "apt-get ${*: -3}"; }
        apt-mark() { if [ "$1" = showmanual ]; then printf '%s\\n' #{manual.join(' ')}; fi; }
        xargs() { [ "$1" != -r ] || shift; echo "$* $(tr '\\n' ' ')"; }
      SH
      output, status = Open3.capture2e("bash", "-c", "#{stubs}\n#{steps.gsub('/usr/sbin/policy-rc.d', "#{folder}/policy")}\nclear_out")
      expect(status).to be_success, output
      expect(Dir.children(folder)).to be_empty
      output
    end
  end

  it "keeps drivers and what somebody added, and lets go of the apps" do
    output = clear_out(steps, chosen: %w[tailscale firefox-esr chromium], manual: %w[tailscale chromium firefox-esr libreoffice-writer])
    expect(output).to include "purge gnome-shell"
    expect(output[/apt-mark manual .*/].split).to include("chromium", "foot", "firmware-iwlwifi", "linux-image-amd64", "tailscale")
    expect(output[/apt-mark manual .*/]).not_to match(/firefox|6\.12/)
    expect(output[/apt-mark auto .*/].split.drop(2)).to eq %w[firefox-esr libreoffice-writer]
  end
end
