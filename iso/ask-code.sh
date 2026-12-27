#!/bin/sh
# Runs inside the Debian installer, once the network is up. Swaps the code for
# this device's token before the disk is touched, so a wrong code costs nothing.
set -e
. /usr/share/debconf/confmodule
SERVER=$(cat /kiosk/server)

# The largest disk that is built in and big enough. A USB stick, including the
# one this is running from, is never a candidate.
find_disk() {
  best="" best_size=20000000 # in 512-byte sectors: about 10 GB
  for path in /sys/block/*; do
    name=${path##*/}
    case "$name" in sd*|nvme*n*|vd*|mmcblk*) ;; *) continue ;; esac
    case "$name" in *boot*|*rpmb*) continue ;; esac
    [ "$(cat "$path/removable")" = 0 ] || continue
    case "$(readlink -f "$path")" in */usb*) continue ;; esac
    size=$(cat "$path/size")
    if [ "$size" -gt "$best_size" ]; then best=$name best_size=$size; fi
  done
  [ -n "$best" ] && echo "/dev/$best"
}

db_x_loadtemplatefile /kiosk/kiosk.templates kiosk
db_settitle kiosk/title

while ! DISK=$(find_disk); do
  db_fset kiosk/no-disk seen false
  db_input critical kiosk/no-disk || true
  db_go || true
  sleep 2
done
name=${DISK#/dev/}
model=$(cat "/sys/block/$name/device/model" 2>/dev/null | sed 's/ *$//') || true
size=$(($(cat "/sys/block/$name/size") / 2000000))

while :; do
  db_subst kiosk/code SERVER "$SERVER"
  db_subst kiosk/code DISK "${model:-$name}, $size GB"
  db_fset kiosk/code seen false
  db_set kiosk/code ""
  db_input critical kiosk/code || true
  db_go || continue
  db_get kiosk/code
  code=$(echo "$RET" | tr -cd 'A-Za-z0-9')
  [ -n "$code" ] || continue

  answer=$(wget -q -O - --content-on-error --post-data="code=$code" "$SERVER/device/enroll" 2>/dev/null) || true
  token=$(echo "$answer" | sed -n 's/^token=//p')
  if [ -n "$token" ]; then
    (umask 077; echo "$token" > /kiosk/token)
    break
  fi
  message=$(echo "$answer" | sed -n 's/^error=//p')
  db_subst kiosk/problem MESSAGE "${message:-Could not reach $SERVER. Check the network.}"
  db_fset kiosk/problem seen false
  db_input critical kiosk/problem || true
  db_go || true
done

db_set partman-auto/disk "$DISK"
db_fset partman-auto/disk seen true
db_set grub-installer/bootdev "$DISK"
db_fset grub-installer/bootdev seen true
