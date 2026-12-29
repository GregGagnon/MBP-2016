#!/usr/bin/env bash
# Print the kernel series (e.g. "7.2 7.3") the vendored CS8409 audio driver
# accepts. The audio spec's %prep refuses any other series; this reads that
# same case pattern so the build check and the kernel watch never disagree
# with the spec itself.
#
#   files/scripts/lib/supported-kernels.sh                 # list series
#   files/scripts/lib/supported-kernels.sh 7.3.10-300.fc45 # exit 0 if supported, 1 if not
#
# Used both at image build time and by the repository tooling.
set -euo pipefail

FILES=$(cd "$(dirname "$0")/../.." && pwd)
SPEC=${SPEC:-$FILES/upstream/rcarmo/packaging/macbook-cs8409-kmod.spec}

# Matches e.g.:  case "${kv%%-*}" in 7.2.*|7.3.*) ;;
series=$(grep -oE 'case "\$\{kv%%-\*\}" in [0-9.*|]+\)' "$SPEC" \
  | sed -E 's/.* in ([^)]*)\)/\1/' | tr '|' '\n' | sed 's/\.\*$//' | sort -uV | xargs)

[[ -n $series ]] || { echo "could not find the kernel-series gate in $SPEC" >&2; exit 2; }

if [[ $# -eq 0 ]]; then
  echo "$series"
  exit 0
fi

kseries=$(echo "$1" | cut -d. -f1-2)
for s in $series; do
  [[ $s == "$kseries" ]] && exit 0
done
exit 1
