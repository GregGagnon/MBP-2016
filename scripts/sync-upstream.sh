#!/usr/bin/env bash
# Re-vendor the MacBookPro13,2 drivers and configuration kit from
# rcarmo/fedora-silverblue-macbook into files/upstream/rcarmo/.
#
#   scripts/sync-upstream.sh            # latest upstream main
#   scripts/sync-upstream.sh <ref>      # a specific commit, tag or branch
#
# Only the pieces the image build uses are copied, byte for byte:
#   - the two canonical kmod specs and the Source0 tarballs they reference
#   - rebuild-kit/files/ (configuration, firmware NVRAM, helper scripts)
#   - LICENSE
# files/upstream/rcarmo/UPSTREAM records the pinned commit.
# Local adaptations live in files/scripts/, never in the vendored copy.
set -euo pipefail

UPSTREAM_URL=${UPSTREAM_URL:-https://github.com/rcarmo/fedora-silverblue-macbook.git}
REF=${1:-main}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="$ROOT/files/upstream/rcarmo"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git clone --quiet --filter=blob:none "$UPSTREAM_URL" "$work/src"
git -C "$work/src" checkout --quiet "$REF"
src="$work/src"
commit=$(git -C "$src" rev-parse HEAD)
date=$(git -C "$src" log -1 --format=%cs)

stage="$work/stage"
mkdir -p "$stage/packaging/tarballs" "$stage/rebuild-kit"

for spec in macbook-cs8409-kmod.spec macbook-t1-touchbar-kmod.spec; do
  [[ -f $src/packaging/$spec ]] || { echo "upstream lost packaging/$spec" >&2; exit 1; }
  cp -p "$src/packaging/$spec" "$stage/packaging/"
  name=$(sed -n 's/^%global modname //p' "$src/packaging/$spec")
  version=$(sed -n 's/^Version: *//p' "$src/packaging/$spec")
  tarball="$name-$version.tar.gz"
  [[ -f $src/packaging/tarballs/$tarball ]] || { echo "upstream lacks $tarball for $spec" >&2; exit 1; }
  cp -p "$src/packaging/tarballs/$tarball" "$stage/packaging/tarballs/"
done

cp -a "$src/rebuild-kit/files" "$stage/rebuild-kit/files"
cp -p "$src/LICENSE" "$stage/LICENSE"

cat > "$stage/UPSTREAM" <<EOF
url=$UPSTREAM_URL
commit=$commit
date=$date
EOF

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
mv "$stage" "$DEST"

echo "Vendored $UPSTREAM_URL at $commit ($date)"
echo "Supported kernel series: $("$ROOT/files/scripts/lib/supported-kernels.sh")"
