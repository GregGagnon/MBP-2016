#!/usr/bin/env bash
# Build the MacBookPro13,2 out-of-tree drivers for the image's own kernel and
# install them as ordinary kmod RPMs:
#   - macbook-t1-touchbar: apple_ibridge, apple_touchbar, macbook_t1_socw, macbook_tb_rtd3
#   - macbook-cs8409:      snd-hda-codec-cs8409 (Apple amp init + resume fix)
#
# The vendored upstream specs are used unchanged. Passing --define "kernels KVER"
# makes kmodtool emit kernel-specific kmod packages instead of akmods, which is
# how Universal Blue builds its own kmods. Fedora Atomic has no DKMS/akmods at
# runtime, so the modules must be in the image.
#
# The audio spec refuses kernel series it has not been reviewed for (currently
# 7.2 and 7.3). When the base image moves to such a kernel this build fails on
# purpose: the published image stays at the last good build rather than
# shipping without sound.
set -euo pipefail

FILES=$(cd "$(dirname "$0")/.." && pwd)
UPSTREAM="$FILES/upstream/rcarmo"
WORK=/tmp/macbook-kmods

mapfile -t kernels < <(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n')
[[ ${#kernels[@]} -eq 1 ]] || { echo "expected exactly one kernel-core, found: ${kernels[*]}" >&2; exit 1; }
KVER=${kernels[0]}
echo "Image kernel: $KVER"
echo "Upstream: $(tr '\n' ' ' < "$UPSTREAM/UPSTREAM")"

if ! bash "$FILES/scripts/lib/supported-kernels.sh" "$KVER"; then
  echo "::error::Kernel $KVER is not supported by the vendored CS8409 audio driver" \
       "(supported series: $(bash "$FILES/scripts/lib/supported-kernels.sh"))." \
       "Wait for an upstream update or pin the base image to an older build." >&2
  exit 1
fi

# --- build dependencies -------------------------------------------------------
# kernel-devel must match the image kernel exactly. Universal Blue sometimes
# ships a kernel that is no longer the newest in the Fedora repos, so fall back
# to Koji, which keeps every build.
KVR=${KVER%.x86_64}          # 7.3.10-300.fc45
KV=${KVR%%-*}                # 7.3.10
KR=${KVR#*-}                 # 300.fc45
devel_pkg="kernel-devel-$KVER"
rpm -qa --qf '%{NAME}\n' | sort -u > "$WORK.before"   # to remove exactly what the build adds
if ! dnf -y install --setopt=install_weak_deps=False "$devel_pkg"; then
  echo "kernel-devel $KVER not in repos; fetching from Koji"
  mkdir -p "$WORK/koji"
  curl -fsSL --retry 3 -o "$WORK/koji/$devel_pkg.rpm" \
    "https://kojipkgs.fedoraproject.org/packages/kernel/$KV/$KR/x86_64/$devel_pkg.rpm"
  dnf -y install --setopt=install_weak_deps=False "$WORK/koji/$devel_pkg.rpm"
fi
dnf -y install --setopt=install_weak_deps=False \
  rpm-build kmodtool redhat-rpm-config gcc make
[[ -d /usr/src/kernels/$KVER ]] || { echo "kernel-devel tree for $KVER missing" >&2; exit 1; }

# --- build ---------------------------------------------------------------------
top="$WORK/rpmbuild"
mkdir -p "$top"/{SOURCES,SPECS,BUILD,RPMS,SRPMS}
cp "$UPSTREAM"/packaging/tarballs/*.tar.gz "$top/SOURCES/"
cp "$UPSTREAM"/packaging/*.spec "$top/SPECS/"

for spec in "$top"/SPECS/*.spec; do
  echo "=== rpmbuild $(basename "$spec") for $KVER"
  rpmbuild -bb \
    --define "_topdir $top" \
    --define "kernels $KVER" \
    "$spec"
done

mapfile -t built < <(find "$top/RPMS" -name '*.rpm' | sort)
printf 'Built: %s\n' "${built[@]##*/}"

# Remove exactly the packages the build pulled in (toolchain, kernel-devel),
# so none of them end up in the image, before installing the result.
mapfile -t added < <(rpm -qa --qf '%{NAME}\n' | sort -u | comm -13 "$WORK.before" -)
if (( ${#added[@]} )); then
  echo "Removing build-only packages: ${added[*]}"
  dnf -y remove "${added[@]}"
fi
rm -f "$WORK.before"

dnf -y install --setopt=install_weak_deps=False "${built[@]}"
depmod -a "$KVER"

# --- verify --------------------------------------------------------------------
fail=0
check_module() {   # module  expected-path-substring
  local path
  path=$(modinfo -k "$KVER" -n "$1" 2>/dev/null) || { echo "MISSING module $1" >&2; fail=1; return; }
  if [[ $path != *"$2"* ]]; then
    echo "WRONG module $1 -> $path (expected $2)" >&2; fail=1; return
  fi
  echo "ok  $1 -> $path"
}
check_module apple_ibridge        extra/macbook-t1-touchbar
check_module apple_touchbar       extra/macbook-t1-touchbar
check_module macbook_t1_socw      extra/macbook-t1-touchbar
check_module snd_hda_codec_cs8409 extra/macbook-cs8409   # must win over Fedora's stock codec
check_module applespi             kernel/                # in-kernel keyboard/trackpad
check_module brcmfmac             kernel/
grep -qx 'options apple_ibridge skip_acpi_power=1' /usr/lib/modprobe.d/macbook-t1-touchbar.conf \
  || { echo "apple_ibridge skip_acpi_power=1 guard missing" >&2; fail=1; }
(( fail == 0 )) || exit 1

rm -rf "$WORK"
echo "MacBook kmods installed for $KVER"
