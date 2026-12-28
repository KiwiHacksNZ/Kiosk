#!/bin/bash
# Turns a Debian 13 machine into a kiosk and nothing else: a desktop that is on it
# goes, with its apps. Files in home folders stay.
#
#   wget -qO- __KIOSK_SERVER__/install | bash
#
# Options, after `bash -s --`:
#   --code CODE   enrol with this code instead of asking for one
#   --keep-ssh    leave SSH reachable from the network
#   --update      refresh the software on a machine that is already a kiosk
#   --uninstall   give the machine back
#   --no-reboot   do not restart at the end
#   --unattended  never ask anything; the machine must already have its token
#
# The whole script is inside main() so that a download cut short does nothing.
set -Eeuo pipefail

SERVER="__KIOSK_SERVER__"
LOG=/var/log/kiosk-install.log
CHOSEN=/var/lib/kiosk/chosen-packages
PACKAGES=(
  chromium chromium-sandbox cage wlr-randr foot xwayland ruby curl ca-certificates
  pipewire pipewire-pulse wireplumber
  network-manager wpasupplicant iw nftables pciutils mokutil procps cpio busybox initramfs-tools
  libpam-systemd dbus-user-session libgl1-mesa-dri unattended-upgrades
  fonts-noto-core fonts-noto-mono fonts-noto-color-emoji
)
CODE="" KEEP_SSH="" UPDATE="" REBOOT=1 UNATTENDED="" DESKTOP=""

main() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --code) CODE=${2:?--code needs a code}; shift ;;
      --keep-ssh) KEEP_SSH=1 ;;
      --update) UPDATE=1 REBOOT="" ;;
      --uninstall) uninstall; exit ;;
      --no-reboot) REBOOT="" ;;
      --unattended) UNATTENDED=1 ;;
      *) die "Unknown option: $1" ;;
    esac
    shift
  done

  export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
  check_machine
  trap 'failed $LINENO' ERR
  mkdir -p /etc/kiosk /var/lib/kiosk
  chmod 700 /etc/kiosk

  if [ -n "$UPDATE" ]; then
    [ -s /etc/kiosk/token ] || [ -s /etc/kiosk/server ] || die "This machine is not a kiosk yet."
  else
    printf '%s\n' "$SERVER" > /etc/kiosk/server
    DESKTOP=$(desktops)
    [ -s /etc/kiosk/token ] || enroll
    if [ -z "$KEEP_SSH" ] && interactive && systemctl is-active -q ssh 2>/dev/null; then
      whiptail --title "Kiosk setup" --defaultno --yesno \
        "SSH is running on this machine.\n\nKeep it reachable from the network? Choose No unless you need it for repairs." 11 64 < /dev/tty && KEEP_SSH=1
    fi
    if [ -n "$KEEP_SSH" ]; then touch /etc/kiosk/keep-ssh; else rm -f /etc/kiosk/keep-ssh; fi
  fi

  step "Installing the browser and display software" install_packages
  [ -n "$UPDATE" ] || step "Removing what a kiosk does not need" clear_out
  step "Installing the kiosk software" install_agent
  step "Finding drivers for this hardware" install_drivers
  step "Preparing the network" move_wifi
  step "Locking the machine down" lock_down
  step "Preparing the boot screen" boot_screen
  step "Finishing" finish

  if [ -n "$UPDATE" ]; then
    systemctl restart kiosk-agent kiosk-browser
  elif [ -n "$REBOOT" ]; then
    echo
    echo "Done. Restarting into kiosk mode in 5 seconds."
    sleep 5
    # A desktop whose files are gone does not always close when asked.
    [ -z "$DESKTOP" ] || systemd-run -q bash -c "systemctl kill -s KILL 'session-*.scope'; systemctl reboot"
    systemctl reboot
  else
    echo "Done. Restart to begin kiosk mode."
  fi
}

die() { echo "$*" >&2; exit 1; }

failed() {
  echo >&2
  echo "Setup stopped (line $1). The last lines of $LOG:" >&2
  tail -n 15 "$LOG" >&2 || true
  if [ -n "$UPDATE" ]; then
    tail -n 15 "$LOG" > /var/lib/kiosk/update-failed || true
    systemctl restart kiosk-agent || true
  fi
  exit 1
}

interactive() { [ -z "$CODE$UNATTENDED" ] && { : < /dev/tty; } 2>/dev/null; }

step() {
  printf '  %s... ' "$1"
  echo "== $1" >> "$LOG"
  "$2" >> "$LOG" 2>&1
  echo "done"
}

check_machine() {
  [ "$(id -u)" -eq 0 ] || die "Run this as root."
  . /etc/os-release
  [ "${ID:-}" = debian ] || die "This needs Debian 13. This machine runs ${PRETTY_NAME:-something else}."
  [ "${VERSION_ID:-}" = 13 ] || die "This needs Debian 13. This machine runs $PRETTY_NAME. Touchscreens are unreliable with the older display software in Debian 12."
}

# --- enrolment ----------------------------------------------------------------

fetch() { # fetch URL FILE
  if command -v curl >/dev/null; then curl -fsSL --retry 3 "$1" -o "$2"; else wget -q --tries=3 "$1" -O "$2"; fi
}

# Sends the code and prints the server's answer, whether it is yes or no.
send_code() {
  local clean
  clean=$(printf %s "$1" | tr -cd 'A-Za-z0-9')
  if command -v curl >/dev/null; then curl -sS --data "code=$clean" "$SERVER/device/enroll"
  else wget -qO- --content-on-error --post-data="code=$clean" "$SERVER/device/enroll" || true
  fi
}

enroll() {
  local answer message="" desktop=""
  [ -z "$DESKTOP" ] || desktop=" Its desktop and apps will be removed. Files in home folders stay."
  if interactive && ! command -v whiptail >/dev/null; then
    { apt-get update -q && apt-get install -qy whiptail; } >> "$LOG" 2>&1
  fi
  while :; do
    if interactive; then
      CODE=$(whiptail --title "Kiosk setup" --inputbox \
        "${message}Enter the code shown on the dashboard.\n\nThis machine will become a kiosk: it will show only the browser, and its consoles will be turned off.$desktop" \
        16 64 3>&1 1>/dev/tty 2>&3 < /dev/tty) || die "Setup cancelled. Nothing was changed."
      answer=$(send_code "$CODE" 2>&1 || true)
      CODE=""
    else
      [ -n "$CODE" ] || die "There is no terminal to ask for the code on. Use --code."
      answer=$(send_code "$CODE" 2>&1 || true)
    fi

    if [[ $answer =~ (^|$'\n')token=([A-Za-z0-9_-]+) ]]; then
      (umask 077; printf '%s\n' "${BASH_REMATCH[2]}" > /etc/kiosk/token)
      [[ $answer =~ name=([^$'\n']+) ]] && echo "Connected as \"${BASH_REMATCH[1]}\"."
      return
    fi
    if [[ $answer =~ error=([^$'\n']+) ]]; then message="${BASH_REMATCH[1]}.\n\n"; else message="Could not reach $SERVER.\n\n"; fi
    interactive || die "${message%%\\n*}"
  done
}

# --- software ------------------------------------------------------------------

# Debian's own daily updates often run just after a start, as ours do, and only
# one can use the package system at a time.
wait_for_apt() {
  local tries
  for tries in $(seq 180); do
    systemctl show --property=ActiveState apt-daily.service apt-daily-upgrade.service | grep -q =activating || return 0
    sleep 5
  done
  echo "Debian's own updates are still running."
  return 1
}

install_packages() {
  wait_for_apt
  # For clear_out, before anything here upsets it. Kept if setup has to run again.
  [ -e "$CHOSEN" ] || [ -n "$UPDATE" ] || apt-mark showmanual > "$CHOSEN"
  apt-get update -q
  if [ -n "$UPDATE" ]; then
    # Settings files we changed stay as they are. A package that will not upgrade
    # should not keep the kiosk's own software back.
    apt-get -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confold upgrade -qy --with-new-pkgs ||
      echo "Some system updates could not be installed."
  fi
  apt-get -o DPkg::Lock::Timeout=300 install -qy --no-install-recommends "${PACKAGES[@]}" libspa-0.2-bluetooth-
}

# The installed packages that own files like these.
owners() { { dpkg -S "$@" 2>/dev/null || true; } | sed -n '/^diversion by/!s/: .*//p' | tr -d ' ' | tr , '\n' | sort -u; }

# Those of these packages that are here. Names may have a * in them.
installed() { { dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n' "$@" 2>/dev/null || true; } | awk '$1 == "ii" { print $2 }'; }

# The desktops on this machine, what signs people in to them, and what hides the start.
desktops() {
  { owners '/usr/share/xsessions/*' '/usr/share/wayland-sessions/*' '/usr/lib/systemd/system/plymouth-start.service'
    owners "$(readlink -f /etc/systemd/system/display-manager.service)"
  } | grep -vxF "$(printf '%s\n' "${PACKAGES[@]}")" || true
}

# Takes away the desktop, everything that has a place in its menu, and then all that
# was only there for those. What somebody added besides, such as a VPN, stays.
clear_out() {
  local list keep signin hold=/usr/sbin/policy-rc.d status=0
  mapfile -t list < <(owners '/usr/share/applications/*.desktop'; installed 'task-*')
  # Drivers and the like, which a desktop's own list may be all that keeps here.
  keep=$({
    grep -vxF "$(printf '%s\n' "${list[@]}")" "$CHOSEN"
    installed "${PACKAGES[@]}" 'firmware-*' '*-microcode' '*-dkms' 'linux-image-*64' 'linux-headers-*64' 'grub-*' \
      shim-signed efibootmgr 'cryptsetup*' lvm2 mdadm openssh-server sudo whiptail wget | grep -vE '^linux-.*[0-9]\.[0-9]'
  } | sort -u)

  # This may be running in a window of the desktop it removes. Leaving the sign-in
  # screen going until the restart, and with it the desktop, lets this finish.
  signin=$(basename "$(readlink -f /etc/systemd/system/display-manager.service)" .service)
  if [ -e "$hold" ]; then hold=""; else
    printf '#!/bin/sh\ncase "$1" in %s*|display-manager*) exit 101 ;; esac\n' "${signin%%[0-9]*}" > "$hold"
    chmod 755 "$hold"
  fi
  mapfile -t list < <(desktops)
  [ ${#list[@]} -eq 0 ] || remove purge "${list[@]}" || status=$?
  # Removing a bundle marks all it brought as asked for by hand, so this comes after.
  installed '*' | grep -xF "$keep" | xargs apt-mark manual
  apt-mark showmanual | { grep -vxF "$keep" || true; } | xargs -r apt-mark auto
  remove autoremove --purge || status=$?
  [ -z "$hold" ] || rm -f "$hold"
  [ "$status" -ne 0 ] || rm -f "$CHOSEN"
  return "$status"
}

remove() {
  apt-get -o DPkg::Lock::Timeout=300 -o APT::AutoRemove::RecommendsImportant=false -o APT::AutoRemove::SuggestsImportant=false -qy "$@"
}

install_agent() {
  local download version
  download=$(mktemp -d)
  fetch "$SERVER/install/agent.tar.gz" "$download/agent.tar.gz"
  mkdir "$download/agent"
  tar -xzf "$download/agent.tar.gz" -C "$download/agent" --no-same-owner
  version=$(cat "$download/agent/VERSION")
  [[ $version =~ ^[0-9a-f]{12}$ ]] || { echo "Unexpected download"; return 1; }
  mkdir -p /opt/kiosk/releases
  rm -rf "/opt/kiosk/releases/$version"
  mv "$download/agent" "/opt/kiosk/releases/$version"
  chmod 755 "/opt/kiosk/releases/$version"
  rm -rf "$download"
  # Swapped in one step, so there is always a complete version to start.
  ln -sfn "releases/$version" /opt/kiosk/next
  mv -T /opt/kiosk/next /opt/kiosk/current
  find /opt/kiosk/releases -mindepth 1 -maxdepth 1 ! -name "$version" -exec rm -rf {} +
  install -m644 /opt/kiosk/current/systemd/*.service /etc/systemd/system/
  install -m644 /opt/kiosk/current/udev/*.rules /etc/udev/rules.d/
  udevadm control --reload
  udevadm trigger --action=change --subsystem-match=input --subsystem-match=video4linux
  # Keyboards and mice on USB stop working from now on. A touchscreen may be on
  # USB too, so note which ones are here.
  [ -e /var/lib/kiosk/usb-touchscreens.json ] ||
    ruby -I/opt/kiosk/current/lib -rkiosk/usb_guard -e 'Kiosk::UsbGuard.learn'

  id kiosk >/dev/null 2>&1 || useradd --system --user-group --home-dir /var/lib/kiosk-browser --shell /usr/sbin/nologin kiosk
  usermod -aG video,render,audio kiosk
  install -d -o kiosk -g kiosk -m700 /var/lib/kiosk-browser
}

install_drivers() {
  # Missing firmware should not leave a half-built kiosk. It is reported on the
  # dashboard, and can be tried again from there.
  /opt/kiosk/current/bin/kiosk-drivers || echo "Some drivers could not be installed."
}

# A minimal Debian keeps its Wi-Fi in /etc/network/interfaces, which cannot be
# changed from the staff menu. Hand it to NetworkManager, from the next boot.
move_wifi() {
  local file=/etc/network/interfaces ssid psk made security=()
  # Looking for networks under a made-up address, then changing to the real one to
  # join, takes longer. A kiosk stays where it is and has nothing to hide.
  mkdir -p /etc/NetworkManager/conf.d
  printf '[device]\nwifi.scan-rand-mac-address=no\n' > /etc/NetworkManager/conf.d/kiosk.conf
  systemctl enable NetworkManager
  # A desktop can keep a network for one person, who will not be signing in again.
  sed -i '/^permissions=/d' /etc/NetworkManager/system-connections/*.nmconnection 2>/dev/null || true
  [ -e "$file" ] && grep -qP '^\s*iface\s+(?!lo\b)' "$file" || return 0
  if grep -rqsE '^\s*iface\s+\S+\s+inet6?\s+static' "$file" "$file.d"; then
    echo "Leaving $file alone because it sets a fixed address."
    return 0
  fi
  if grep -qE '^\s*(wpa|wireless)-' "$file"; then
    ssid=$(sed -nE 's/^\s*(wpa-ssid|wireless-essid)\s+(.*\S)\s*$/\2/p' "$file" | head -n1)
    psk=$(sed -nE 's/^\s*wpa-psk\s+(.*\S)\s*$/\1/p' "$file" | head -n1)
    ssid=${ssid#\"} ssid=${ssid%\"} psk=${psk#\"} psk=${psk%\"}
    [ -n "$psk" ] && security=(wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$psk")
    made=$(mktemp)
    # Better the old way than no network at all.
    if [ -z "$ssid" ] || grep -qE '^\s*(wpa-(conf|eap|identity)|wireless-key)' "$file" ||
      ! nmcli --offline connection add type wifi con-name kiosk-wifi ssid "$ssid" "${security[@]}" > "$made"; then
      rm -f "$made"
      echo "Leaving $file alone because its Wi-Fi could not be moved. The staff menu cannot change it."
      return 0
    fi
    install -m600 "$made" /etc/NetworkManager/system-connections/kiosk-wifi.nmconnection
    rm -f "$made"
  fi
  [ -e "$file.before-kiosk" ] || cp -p "$file" "$file.before-kiosk"
  printf 'auto lo\niface lo inet loopback\n' > "$file"
}

# --- lockdown -------------------------------------------------------------------

lock_down() {
  # No consoles to switch to.
  mkdir -p /etc/systemd/logind.conf.d /etc/systemd/system.conf.d
  cat > /etc/systemd/logind.conf.d/kiosk.conf <<CONF
[Login]
NAutoVTs=0
ReserveVT=0
HandlePowerKey=ignore
HandlePowerKeyLongPress=ignore
HandleRebootKey=ignore
HandleRebootKeyLongPress=ignore
HandleSuspendKey=ignore
HandleHibernateKey=ignore
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
CONF
  systemctl mask getty@tty1.service autovt@.service getty.target serial-getty@.service console-getty.service

  # Ctrl+Alt+Del does nothing, however many times it is pressed, and neither do
  # the kernel's own magic keys.
  systemctl mask ctrl-alt-del.target
  printf '[Manager]\nCtrlAltDelBurstAction=none\n' > /etc/systemd/system.conf.d/kiosk.conf
  cat > /etc/sysctl.d/90-kiosk.conf <<CONF
kernel.sysrq=0
kernel.ctrl-alt-del=0
kernel.nmi_watchdog=0
vm.dirty_writeback_centisecs=1500
CONF

  systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

  # Nothing comes in. The kiosk reaches out to the dashboard instead.
  local ssh=""
  [ -e /etc/kiosk/keep-ssh ] && ssh="tcp dport 22 accept"
  cat > /etc/kiosk/firewall.nft <<CONF
table inet kiosk
delete table inet kiosk
table inet kiosk {
  chain input {
    type filter hook input priority 0; policy drop;
    ct state established,related accept
    iif lo accept
    icmp type echo-request limit rate 5/second accept
    icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-advert, echo-request } accept
    udp sport 67 udp dport 68 accept
    udp dport 546 accept
    $ssh
  }
  chain forward { type filter hook forward priority 0; policy drop; }
}
CONF

  # The browser user may use the screen and sound, and nothing administrative.
  cat > /etc/pam.d/kiosk <<CONF
auth     required pam_deny.so
account  required pam_unix.so
session  required pam_unix.so
session  required pam_systemd.so class=user type=wayland
CONF

  # A quiet, quick start with nothing to press. Every colour the console has is the
  # background of our screens: it is no black flash between the ones with a picture,
  # and nothing written on it can be seen.
  if [ -e /etc/default/grub ]; then
    mkdir -p /etc/default/grub.d
    cat > /etc/default/grub.d/kiosk.cfg <<'CONF'
GRUB_TIMEOUT=0
GRUB_TIMEOUT_STYLE=hidden
GRUB_RECORDFAIL_TIMEOUT=0
GRUB_DISABLE_RECOVERY=true
GRUB_DISABLE_OS_PROBER=true
paper=
for colour in red=234 grn=230 blu=226; do
  paper="$paper vt.default_${colour%=*}=$(yes "${colour#*=}" | head -n 16 | paste -sd ,)"
done
# Where the firmware already has a picture on the screen, leave the screen as it is.
if [ -d /sys/firmware/efi ]; then GRUB_TERMINAL_OUTPUT=console; fi
GRUB_CMDLINE_LINUX_DEFAULT="quiet loglevel=3 systemd.show_status=false vt.global_cursor_default=0$paper"
CONF
    # Debian's menu says what it is loading, and cannot be told not to.
    printf '#!/bin/sh\necho "set color_normal=black/black"\n' > /etc/grub.d/06_kiosk
    chmod 755 /etc/grub.d/06_kiosk
    # Whoever interrupts the start must not be able to edit it. The password is
    # random and kept nowhere; starting normally never asks for it.
    if [ ! -e /etc/grub.d/01_kiosk ]; then
      local secret hash
      secret=$(head -c 32 /dev/urandom | base64 -w0)
      hash=$(printf '%s\n%s\n' "$secret" "$secret" | grub-mkpasswd-pbkdf2 | grep -o 'grub\.pbkdf2\.\S*')
      [ -n "$hash" ] || { echo "Could not lock the boot menu"; return 1; }
      cat > /etc/grub.d/01_kiosk <<CONF
#!/bin/sh
cat <<'GRUB'
set superusers="kiosk"
password_pbkdf2 kiosk $hash
menuentry_id_option="--unrestricted \$menuentry_id_option"
GRUB
CONF
      chmod 755 /etc/grub.d/01_kiosk
    fi
    update-grub
  fi
}

# What fills the screen until the browser does, and what is loaded first.
boot_screen() {
  local source=/opt/kiosk/current/initramfs target=/etc/initramfs-tools
  /opt/kiosk/current/bin/kiosk-early-drivers --prepare
  printf '#!/bin/sh\n[ ! -x /opt/kiosk/current/bin/kiosk-early-drivers ] || /opt/kiosk/current/bin/kiosk-early-drivers --prepare "$1" || true\n' > /etc/kernel/postinst.d/kiosk
  chmod 755 /etc/kernel/postinst.d/kiosk

  # Made again only when something in it has changed, because it takes a while.
  if cat "$source"/* /opt/kiosk/current/web/booting.png /opt/kiosk/current/bin/kiosk-splash | sha256sum | cmp -s - /var/lib/kiosk/boot-screen; then return; fi
  install -D "$source/hook" "$target/hooks/kiosk"
  install -D "$source/draw" "$target/scripts/init-top/kiosk"
  # Only what this machine needs is loaded before the disk is, so it starts sooner.
  # Nothing here ever hibernates, so there is nothing to look for to resume from.
  # (zz, to come after what Debian's installer wrote about that.)
  printf 'MODULES=dep\nRESUME=none\n' > "$target/conf.d/zz-kiosk"
  if ! update-initramfs -u; then
    echo "Could not work out what this machine needs to start. Including everything."
    echo RESUME=none > "$target/conf.d/zz-kiosk"
    update-initramfs -u
  fi
  cat "$source"/* /opt/kiosk/current/web/booting.png /opt/kiosk/current/bin/kiosk-splash | sha256sum > /var/lib/kiosk/boot-screen
}

finish() {
  # Security updates arrive by themselves; the browser picks its up when it
  # next restarts.
  cat > /etc/apt/apt.conf.d/20auto-upgrades <<CONF
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
CONF
  mkdir -p /etc/systemd/journald.conf.d
  printf '[Journal]\nSystemMaxUse=100M\n' > /etc/systemd/journald.conf.d/kiosk.conf
  systemctl disable bluetooth.service 2>/dev/null || true
  systemctl daemon-reload
  systemctl set-default multi-user.target
  systemctl enable kiosk-agent kiosk-browser kiosk-firewall kiosk-preload kiosk-splash kiosk-drivers
  [ -z "$UPDATE" ] || systemctl restart kiosk-firewall
}

uninstall() {
  [ "$(id -u)" -eq 0 ] || die "Run this as root."
  systemctl disable --now kiosk-browser kiosk-agent kiosk-firewall kiosk-preload kiosk-splash kiosk-drivers 2>/dev/null || true
  nft delete table inet kiosk 2>/dev/null || true
  systemctl unmask getty@tty1.service autovt@.service getty.target serial-getty@.service console-getty.service ctrl-alt-del.target \
    sleep.target suspend.target hibernate.target hybrid-sleep.target
  rm -rf /opt/kiosk /etc/kiosk /var/lib/kiosk /var/lib/kiosk-browser /etc/chromium/policies/managed/kiosk.json /etc/pam.d/kiosk \
    /etc/systemd/system/kiosk-{agent,browser,firewall,preload,splash,drivers}.service /etc/systemd/{logind,system,journald}.conf.d/kiosk.conf \
    /etc/sysctl.d/90-kiosk.conf /etc/default/grub.d/kiosk.cfg /etc/udev/rules.d/{72-kiosk-cameras,90-kiosk-input}.rules /etc/grub.d/{01,06}_kiosk \
    /etc/initramfs-tools/{conf.d/zz-kiosk,hooks/kiosk,scripts/init-top/kiosk} /etc/kernel/postinst.d/kiosk \
    /etc/NetworkManager/conf.d/kiosk.conf
  userdel kiosk 2>/dev/null || true
  update-initramfs -u
  [ ! -e /etc/default/grub ] || update-grub
  systemctl daemon-reload
  echo "This machine is no longer a kiosk. Restart to get its consoles back."
  echo "Its Wi-Fi settings stay in NetworkManager, and the trackpad fix stays installed."
}

main "$@"
