#!/usr/bin/env bash
# Install the upstream MacBookPro13,2 configuration kit into the image.
#
# This is the image-build equivalent of upstream's rebuild-kit/install-files.sh,
# with three deliberate adaptations for an atomic image:
#   1. /usr/local/* goes to /usr/* instead. On Fedora Atomic /usr/local is a
#      symlink into /var, so image updates never reach it. Every reference to
#      /usr/local/ inside the kit's files is rewritten to match.
#   2. The NVRAM's published placeholder MAC is replaced with this image's fixed
#      locally administered address (files/local/wifi-macaddr), instead of a
#      random one generated per install.
#   3. No runtime steps (restorecon, daemon-reload, reloads): the image build
#      labels files, and services are enabled through the recipe.
# The vendored copy in files/upstream/rcarmo is never modified.
set -euo pipefail

FILES=$(cd "$(dirname "$0")/.." && pwd)
KIT="$FILES/upstream/rcarmo/rebuild-kit/files"
NVRAM_REL=etc/firmware/macbook-wifi/brcm/brcmfmac43602-pcie.txt
PLACEHOLDER_MAC=00:90:4c:0d:f4:3e

mac=$(tr -d '[:space:]' < "$FILES/local/wifi-macaddr")
[[ $mac =~ ^[0-9a-f]{2}(:[0-9a-f]{2}){5}$ ]] || { echo "bad MAC in files/local/wifi-macaddr: $mac" >&2; exit 1; }

cd "$KIT"
count=0
while IFS= read -r -d '' f; do
  rel=${f#./}
  case $rel in
    usr/local/*) dst="/usr/${rel#usr/local/}" ;;
    *)           dst="/$rel" ;;
  esac
  install -D -m "$(stat -c %a "$f")" "$f" "$dst"
  # Rewrite /usr/local/ references in text files only.
  if grep -Iq . "$dst" && grep -q '/usr/local/' "$dst"; then
    sed -i 's#/usr/local/#/usr/#g' "$dst"
  fi
  count=$((count + 1))
done < <(find . -type f -print0 | sort -z)

nvram="/$NVRAM_REL"
grep -qx "macaddr=$PLACEHOLDER_MAC" "$nvram" \
  || { echo "upstream NVRAM no longer carries the expected placeholder MAC; review before building" >&2; exit 1; }
sed -i "s/^macaddr=.*/macaddr=$mac/" "$nvram"

# Compile the dconf defaults (no idle suspend on AC, 15 min on battery).
dconf update

# Nothing may still point at /usr/local.
if grep -rIl '/usr/local/' /usr/sbin/macbook-* /usr/bin/lg-brightness \
     /etc/systemd/system/macbook-* /etc/systemd/system/systemd-suspend.service.d \
     /etc/udev/rules.d/*macbook* /etc/udev/rules.d/70-lg-ultrafine-brightness.rules \
     /usr/share/applications/lg-brightness.desktop 2>/dev/null; then
  echo "leftover /usr/local references (listed above)" >&2
  exit 1
fi

echo "Installed $count files from the upstream kit; Wi-Fi NVRAM macaddr=$mac"
