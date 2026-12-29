#!/usr/bin/env bash
# Install the official Claude Desktop Linux beta into the image.
#
# Anthropic publishes it only as a .deb in a signed apt repository; Fedora is
# not officially supported yet (https://code.claude.com/docs/en/desktop-linux).
# This takes the newest package from that repository, verifies it the way apt
# would (Release signature -> Packages checksum -> .deb checksum), unpacks it
# into /usr, and repeats the parts of the package's postinst that apply here:
# GNOME search provider, MIME types and the `ccd` launcher link. (The AppArmor
# profile and apt source registration do not apply to Fedora.)
set -euo pipefail

REPO=https://downloads.claude.ai/claude-desktop/apt/stable
KEY_URL=https://downloads.claude.ai/claude-desktop/key.asc
KEY_FPR=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE   # Anthropic Claude Code Release Signing
WORK=/tmp/claude-desktop
mkdir -p "$WORK"
cd "$WORK"

fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }

# --- verify the repository ------------------------------------------------------
export GNUPGHOME="$WORK/gnupg"
mkdir -m 700 -p "$GNUPGHOME"
fetch "$KEY_URL" key.asc
gpg --batch --quiet --import key.asc
gpg --batch --with-colons --fingerprint | grep -qx "fpr:::::::::$KEY_FPR:" \
  || { echo "Claude Desktop repo key fingerprint mismatch" >&2; exit 1; }
gpg --batch --export "$KEY_FPR" > keyring.gpg

# Release + detached Release.gpg rather than InRelease: as of 2026-12-28 the
# inline signature on InRelease fails verification (BAD) although its text is
# identical to Release, whose detached signature verifies. Same key either way.
fetch "$REPO/dists/stable/Release" Release
fetch "$REPO/dists/stable/Release.gpg" Release.gpg
gpgv --keyring "$WORK/keyring.gpg" Release.gpg Release

fetch "$REPO/dists/stable/main/binary-amd64/Packages" Packages
want=$(awk '/^SHA256:/{s=1;next} /^[A-Za-z]/{s=0} s && $3=="main/binary-amd64/Packages"{print $1}' Release)
[[ -n $want ]] || { echo "Packages checksum not found in Release" >&2; exit 1; }
echo "$want  Packages" | sha256sum -c --quiet

# --- pick the newest claude-desktop -----------------------------------------------
read -r version filename sha256 < <(awk '
  /^Package: /  {pkg=$2}
  /^Version: /  {ver=$2}
  /^Filename: / {file=$2}
  /^SHA256: /   {sha=$2}
  /^$/ { if (pkg=="claude-desktop") print ver, file, sha; pkg=ver=file=sha="" }
  END  { if (pkg=="claude-desktop") print ver, file, sha }
' Packages | sort -V -k1,1 | tail -1)
[[ -n ${filename:-} ]] || { echo "claude-desktop not found in Packages" >&2; exit 1; }
echo "Claude Desktop $version ($filename)"

fetch "$REPO/$filename" claude-desktop.deb
echo "$sha256  claude-desktop.deb" | sha256sum -c --quiet

# --- unpack -----------------------------------------------------------------------
# A .deb is an ar archive of control.tar.* and data.tar.*. Extract data.tar.* with
# Python, so no extra packages are needed in the image.
python3 -I - claude-desktop.deb <<'PY'
import sys
with open(sys.argv[1], 'rb') as f:
    assert f.read(8) == b'!<arch>\n', 'not an ar archive'
    while header := f.read(60):
        name = header[:16].decode().strip().rstrip('/')
        size = int(header[48:58])
        data = f.read(size)
        if size % 2:
            f.read(1)
        if name.startswith('data.tar'):
            open(name, 'wb').write(data)
            print('extracted', name)
            break
    else:
        sys.exit('no data.tar in package')
PY
mkdir root
tar -xf data.tar.* -C root
[[ -x root/usr/lib/claude-desktop/claude-desktop ]] || { echo "unexpected package layout" >&2; exit 1; }
cp -a root/usr/. /usr/

# --- what postinst does, where it applies -----------------------------------------
app=/usr/lib/claude-desktop
sp="$app/resources/gnome-search-provider"
if [[ -d $sp ]]; then
  install -Dm644 "$sp/com.anthropic.Claude.search-provider.ini" \
    /usr/share/gnome-shell/search-providers/com.anthropic.Claude.search-provider.ini
  install -Dm644 "$sp/com.anthropic.Claude.SearchProvider.service" \
    /usr/share/dbus-1/services/com.anthropic.Claude.SearchProvider.service
fi
if [[ -f $app/resources/linux-mime/com.anthropic.Claude.xml ]]; then
  install -Dm644 "$app/resources/linux-mime/com.anthropic.Claude.xml" \
    /usr/share/mime/packages/com.anthropic.Claude.xml
  update-mime-database /usr/share/mime
fi
if [[ -x $app/resources/bin/ccd && ! -e /usr/bin/ccd ]]; then
  ln -s ../lib/claude-desktop/resources/bin/ccd /usr/bin/ccd
fi
gtk-update-icon-cache -q /usr/share/icons/hicolor 2>/dev/null || true

gpgconf --kill all 2>/dev/null || true
cd /
rm -rf "$WORK"
echo "Installed Claude Desktop $version"
