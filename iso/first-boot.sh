#!/bin/bash
# The first start after installing from the USB stick: fetches the kiosk
# software, and keeps trying for as long as that takes.
server=$(cat /etc/kiosk/server)
clear
printf '\n  Setting up this kiosk. This takes a few minutes. Leave it switched on.\n\n'
until wget -qO /run/kiosk-install.sh "$server/install" && bash /run/kiosk-install.sh --no-reboot --unattended; do
  printf '\n  That did not work. Trying again in 20 seconds.\n\n'
  sleep 20
done
systemctl disable kiosk-first-boot.service
systemctl reboot
