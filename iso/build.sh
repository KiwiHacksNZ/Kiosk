#!/bin/bash
# Builds the kiosk installer: Debian's own network installer with our answers
# added. Needs xorriso, cpio, gzip, curl, gpg and openssl. Does not need root.
#
#   iso/build.sh https://kiosk.example.com [output.iso]
set -euo pipefail
cd "$(dirname "$0")"

SERVER=${1:?Usage: iso/build.sh https://your-dashboard-address [output.iso]}
SERVER=${SERVER%/}
OUTPUT=$(realpath -m "${2:-kiosk-installer.iso}")
WORK=${KIOSK_ISO_WORK:-$PWD/work}
MIRROR=https://cdimage.debian.org/debian-cd/current/amd64/iso-cd
# Debian's CD signing key.
KEY=DF9B9C49EAA9298432589D76DA87E80D6294BE9B

[[ $SERVER =~ ^https?://[^/[:space:]]+$ ]] || { echo "The address should look like https://kiosk.example.com" >&2; exit 1; }
for tool in xorriso cpio gzip curl gpg openssl sha256sum; do
  command -v "$tool" >/dev/null || { echo "Please install $tool." >&2; exit 1; }
done
mkdir -p "$WORK"

echo "Checking Debian's current release..."
curl -fsSL "$MIRROR/SHA256SUMS" -o "$WORK/SHA256SUMS"
curl -fsSL "$MIRROR/SHA256SUMS.sign" -o "$WORK/SHA256SUMS.sign"
export GNUPGHOME=$WORK/gnupg
mkdir -p -m700 "$GNUPGHOME"
gpg --quiet --batch --list-keys "$KEY" >/dev/null 2>&1 || curl -fsSL "https://www.debian.org/CD/key-${KEY: -16}.txt" | gpg --quiet --batch --import
gpg --quiet --batch --status-fd 1 --verify "$WORK/SHA256SUMS.sign" "$WORK/SHA256SUMS" 2>/dev/null | grep -q "VALIDSIG.*$KEY" \
  || { echo "Debian's signature did not check out. Stopping." >&2; exit 1; }
name=$(grep -oE 'debian-[0-9.]+-amd64-netinst\.iso' "$WORK/SHA256SUMS" | head -n1)
expected=$(grep " $name\$" "$WORK/SHA256SUMS" | cut -d' ' -f1)
if ! echo "$expected  $WORK/$name" | sha256sum --check --status 2>/dev/null; then
  echo "Downloading $name..."
  curl -fL --progress-bar "$MIRROR/$name" -o "$WORK/$name"
  echo "$expected  $WORK/$name" | sha256sum --check --status || { echo "The download is damaged. Stopping." >&2; exit 1; }
fi

echo "Adding the kiosk setup..."
tree=$WORK/tree
rm -rf "$tree"
mkdir -p "$tree/initrd/kiosk"
sed "s|__ROOT_PASSWORD__|$(openssl rand -base64 48 | openssl passwd -6 -stdin)|" preseed.cfg > "$tree/initrd/preseed.cfg"
cp ask-code.sh finish.sh first-boot.sh kiosk-first-boot.service kiosk.templates "$tree/initrd/kiosk/"
echo "$SERVER" > "$tree/initrd/kiosk/server"

# The kernel accepts several archives one after another, so ours can simply
# follow Debian's.
xorriso -osirrox on -indev "$WORK/$name" -extract /install.amd/initrd.gz "$tree/initrd.gz" 2>/dev/null
chmod u+w "$tree/initrd.gz"
(cd "$tree/initrd" && find . | LC_ALL=C sort | cpio --quiet -o -H newc -R 0:0 | gzip -9n) >> "$tree/initrd.gz"

cat > "$tree/grub.cfg" <<'CONF'
set timeout=3
set default=0
menuentry 'Install kiosk' {
    set gfxpayload=keep
    linux  /install.amd/vmlinuz vga=788 auto=true priority=critical --- quiet
    initrd /install.amd/initrd.gz
}
CONF
cat > "$tree/isolinux.cfg" <<'CONF'
default install
prompt 0
timeout 1
label install
  kernel /install.amd/vmlinuz
  append vga=788 initrd=/install.amd/initrd.gz auto=true priority=critical --- quiet
CONF

rm -f "$OUTPUT"
xorriso -indev "$WORK/$name" -outdev "$OUTPUT" -boot_image any replay -volid KIOSK \
  -map "$tree/initrd.gz" /install.amd/initrd.gz \
  -map "$tree/grub.cfg" /boot/grub/grub.cfg \
  -map "$tree/isolinux.cfg" /isolinux/isolinux.cfg \
  -rm_r /install.amd/gtk -- 2>&1 | grep -E 'FAILURE|SORRY|FATAL' && exit 1

echo "Built $OUTPUT for $SERVER"
echo "Write it to a USB stick with: sudo cp $(basename "$OUTPUT") /dev/sdX && sync"
