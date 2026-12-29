#!/usr/bin/env bash
# On bootc/ostree systems, /var in the image is only unpacked at first install;
# later updates never touch it. For directories that third-party packages put
# under /var, write tmpfiles.d entries so systemd creates them at boot, with the
# owner and mode the package gave them.
set -euo pipefail

PACKAGES=(rex google-chrome-stable chatgpt claude-code)
OUT=/usr/lib/tmpfiles.d/mbp-2016-var.conf

{
  echo "# Generated at image build by files/scripts/var-to-tmpfiles.sh"
  for pkg in "${PACKAGES[@]}"; do
    rpm -q "$pkg" >/dev/null 2>&1 || continue
    # grep exits 1 for a package with nothing under /var; that is not an error.
    rpm -ql "$pkg" | { grep '^/var/' || true; } | while IFS= read -r path; do
      [[ -d $path && ! -L $path ]] || continue
      printf 'd %s %s %s %s -\n' "$path" "$(stat -c %a "$path")" "$(stat -c %U "$path")" "$(stat -c %G "$path")"
    done
  done
} > "$OUT"

cat "$OUT"
