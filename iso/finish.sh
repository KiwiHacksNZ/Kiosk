#!/bin/sh
# Runs at the end of the Debian installer. Leaves the rest to the machine's
# first start, when its real kernel can see its real hardware.
set -e
mkdir -p /target/etc/kiosk /target/usr/local/sbin
chmod 700 /target/etc/kiosk
cp /kiosk/server /target/etc/kiosk/server
cp /kiosk/token /target/etc/kiosk/token
chmod 600 /target/etc/kiosk/token
cp /kiosk/first-boot.sh /target/usr/local/sbin/kiosk-first-boot
chmod 755 /target/usr/local/sbin/kiosk-first-boot
cp /kiosk/kiosk-first-boot.service /target/etc/systemd/system/
in-target systemctl enable kiosk-first-boot.service
in-target passwd --lock root
