#!/usr/bin/env bash
# On bootc/ostree systems, /var in the image is only unpacked at first install;
# later updates never touch it. For directories that third-party packages put
# under /var, write tmpfiles.d entries so systemd creates them at boot, with the
# owner and mode the package gave them.
#
# Packages that create system users from %pre scripts (useradd) only change the
# image's /etc/passwd, which a laptop with its own accounts never merges in. For
# every non-root owner found, also write a sysusers.d entry so systemd-sysusers
# creates the user and group at boot when they are missing.
set -euo pipefail

PACKAGES=(rex google-chrome-stable chatgpt claude-code)
TMPFILES=/usr/lib/tmpfiles.d/image-packages-var.conf
SYSUSERS=/usr/lib/sysusers.d/image-packages.conf

declare -A users=() groups=()
{
  echo "# Generated at image build by files/scripts/var-to-tmpfiles.sh"
  for pkg in "${PACKAGES[@]}"; do
    rpm -q "$pkg" >/dev/null 2>&1 || continue
    # grep exits 1 for a package with nothing under /var; that is not an error.
    while IFS= read -r path; do
      [[ -d $path && ! -L $path ]] || continue
      owner=$(stat -c %U "$path") group=$(stat -c %G "$path")
      printf 'd %s %s %s %s -\n' "$path" "$(stat -c %a "$path")" "$owner" "$group"
      [[ $owner != root ]] && users[$owner]=1
      [[ $group != root ]] && groups[$group]=1
    done < <(rpm -ql "$pkg" | { grep '^/var/' || true; })
  done
} > "$TMPFILES"
cat "$TMPFILES"

{
  echo "# Generated at image build by files/scripts/var-to-tmpfiles.sh"
  for g in "${!groups[@]}"; do
    [[ -n ${users[$g]:-} ]] && continue   # a same-named user line creates it
    echo "g $g -"
  done
  for u in "${!users[@]}"; do
    IFS=: read -r _ _ _ gid gecos home shell < <(getent passwd "$u")
    primary=$(getent group "$gid" | cut -d: -f1)
    if [[ $primary == "$u" ]]; then
      id=-
    else
      id="-:$primary"
    fi
    printf 'u %s %s "%s" %s %s\n' "$u" "$id" "${gecos:-$u}" "${home:--}" "${shell:-/usr/sbin/nologin}"
  done
} > "$SYSUSERS"
cat "$SYSUSERS"
