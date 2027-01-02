#!/usr/bin/env bash
# Install the upstream MacBookPro13,2 configuration kit into the image.
#
# This is the image-build equivalent of upstream's rebuild-kit/install-files.sh,
# with four deliberate adaptations for an atomic image:
#   1. /usr/local/* goes to /usr/* instead. On Fedora Atomic /usr/local is a
#      symlink into /var, so image updates never reach it. Every reference to
#      /usr/local/ inside the kit's files is rewritten to match.
#   2. Configuration the kit keeps in /etc goes to the matching vendor directory
#      under /usr/lib wherever one is read (see kit_destination). /usr is
#      replaced whole by every image update; /etc is merged with the laptop's
#      own copy, and a file edited there keeps the local version forever and
#      silently ignores later image updates. To override a vendor file on the
#      laptop, put a file of the same name in the /etc directory.
#   3. The NVRAM keeps upstream's published placeholder MAC, instead of a
#      random one generated per install. An image is the same on every laptop,
#      so any address written here would be shared and public. The address a
#      laptop shows on the air comes from NetworkManager instead: Fedora's
#      22-wifi-mac-addr.conf generates one per laptop and per network, and a
#      random one for scans. The build fails if that default is missing. The
#      NVRAM is also installed under /usr/lib/firmware, so a Wi-Fi rebind
#      after sleep finds it without the firmware_class.path kernel argument.
#   4. No runtime steps (restorecon, daemon-reload, reloads): the image build
#      labels files, and services are enabled through the recipe.
# The vendored copy in files/upstream/rcarmo is never modified.
set -euo pipefail

FILES=$(cd "$(dirname "$0")/.." && pwd)
KIT="$FILES/upstream/rcarmo/rebuild-kit/files"
NVRAM_REL=etc/firmware/macbook-wifi/brcm/brcmfmac43602-pcie.txt
PLACEHOLDER_MAC=00:90:4c:0d:f4:3e

# Print where a kit file (path relative to the kit root) is installed.
# Returns 1 for a location this script has not been taught about.
kit_destination() {
  local rel=$1
  case $rel in
    usr/local/*)                       echo "/usr/${rel#usr/local/}" ;;
    # Vendor directories: same file names, same precedence rules, image-owned.
    etc/systemd/system/*)              echo "/usr/lib/systemd/system/${rel#etc/systemd/system/}" ;;
    etc/systemd/logind.conf.d/*)       echo "/usr/lib/systemd/logind.conf.d/${rel#etc/systemd/logind.conf.d/}" ;;
    etc/systemd/sleep.conf.d/*)        echo "/usr/lib/systemd/sleep.conf.d/${rel#etc/systemd/sleep.conf.d/}" ;;
    etc/udev/rules.d/*)                echo "/usr/lib/udev/rules.d/${rel#etc/udev/rules.d/}" ;;
    etc/modprobe.d/*)                  echo "/usr/lib/modprobe.d/${rel#etc/modprobe.d/}" ;;
    etc/dracut.conf.d/*)               echo "/usr/lib/dracut/dracut.conf.d/${rel#etc/dracut.conf.d/}" ;;
    etc/NetworkManager/dispatcher.d/*) echo "/usr/lib/NetworkManager/dispatcher.d/${rel#etc/NetworkManager/dispatcher.d/}" ;;
    etc/tuned/profiles/*)              echo "/usr/lib/tuned/profiles/${rel#etc/tuned/profiles/}" ;;
    # Stays in /etc, on purpose:
    #   tuned/ppd.conf        tuned-ppd reads only this one path
    #   UPower.conf.d         kept where upstream validated it
    #   dconf/db/local.d      the system dconf database is built in /etc
    #   firmware/macbook-wifi named by the firmware_class.path kernel argument
    #                         and by the kit's dracut include
    etc/tuned/ppd.conf | etc/UPower/UPower.conf.d/* | etc/dconf/db/local.d/* | etc/firmware/macbook-wifi/*)
                                       echo "/$rel" ;;
    *)                                 return 1 ;;
  esac
}

cd "$KIT"
installed=() unknown=()
while IFS= read -r -d '' f; do
  rel=${f#./}
  if ! dst=$(kit_destination "$rel"); then
    unknown+=("$rel")
    continue
  fi
  install -D -m "$(stat -c %a "$f")" "$f" "$dst"
  # Rewrite /usr/local/ references in text files only.
  if grep -Iq . "$dst" && grep -q '/usr/local/' "$dst"; then
    sed -i 's#/usr/local/#/usr/#g' "$dst"
  fi
  installed+=("$dst")
done < <(find . -type f -print0 | sort -z)

# A kit path with no rule is new upstream. Decide where it belongs (a /usr/lib
# vendor directory if the consumer reads one, /etc otherwise) and add the rule.
if (( ${#unknown[@]} )); then
  printf 'upstream kit file with no install rule: %s\n' "${unknown[@]}" >&2
  echo "add a line for it to kit_destination in files/scripts/install-macbook-config.sh" >&2
  exit 1
fi

nvram="/$NVRAM_REL"
grep -qx "macaddr=$PLACEHOLDER_MAC" "$nvram" \
  || { echo "upstream NVRAM no longer carries the expected placeholder MAC; review before building" >&2; exit 1; }

# Every laptop running this image has that placeholder as its hardware address.
# It must never be the address used on a network: NetworkManager's default for
# Wi-Fi profiles has to generate one.
grep -qsE '^wifi\.cloned-mac-address=stable' /usr/lib/NetworkManager/conf.d/*.conf \
  || { echo "no generated Wi-Fi MAC default in /usr/lib/NetworkManager/conf.d; every laptop would join networks with $PLACEHOLDER_MAC" >&2; exit 1; }

# A second copy on the kernel's default firmware path. The sleep hook unbinds
# Wi-Fi before S3 and rebinds it on wake, and that rebind reads the NVRAM from
# the running system, not the initramfs. The firmware_class.path kernel
# argument points it at the /etc copy, but kernel arguments only reach a laptop
# that was switched with bootc: after an rpm-ostree rebase they are missing,
# the rebind finds no NVRAM, and the radio wakes up 2.4 GHz-only. This copy is
# found with or without the argument. The /etc copy stays: it is the dracut
# include source and what the kernel argument names.
nvram_default=/usr/lib/firmware/brcm/${NVRAM_REL##*/}
install -D -m 0644 "$nvram" "$nvram_default"

# Compile the dconf defaults (no idle suspend on AC, 15 min on battery).
dconf update

# Nothing may still point at /usr/local.
if grep -Il '/usr/local/' "${installed[@]}"; then
  echo "leftover /usr/local references (listed above)" >&2
  exit 1
fi

in_etc=0
for dst in "${installed[@]}"; do [[ $dst == /etc/* ]] && in_etc=$((in_etc + 1)); done
echo "Installed ${#installed[@]} files from the upstream kit ($in_etc in /etc, the rest under /usr); Wi-Fi NVRAM with the placeholder MAC, also at $nvram_default"
