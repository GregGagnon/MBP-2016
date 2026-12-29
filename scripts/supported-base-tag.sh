#!/usr/bin/env bash
# Print the base image tag the recipe should build on:
#   - the release's own moving tag (e.g. "45") while its kernel is one the
#     vendored audio driver accepts;
#   - otherwise the newest dated build of that release (e.g. "45-20261220")
#     whose kernel is still accepted, so the image can keep building.
#
#   scripts/supported-base-tag.sh
#
# Exit status: 0 with the tag on stdout; 3 if the moving tag is unsupported and
# no dated build with a supported kernel is left in the registry; anything else
# is an error (registry unreachable, recipe unreadable).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
RECIPE="$ROOT/recipes/recipe.yml"
MAX_CANDIDATES=${MAX_CANDIDATES:-45}   # newest dated builds to inspect

base=$(sed -nE 's/^base-image: *([^ #]+).*/\1/p' "$RECIPE")
version=$(sed -nE 's/^image-version: *([^ #]+).*/\1/p' "$RECIPE")
[[ $base == ghcr.io/* ]] || { echo "only ghcr.io base images are supported: $base" >&2; exit 2; }
[[ -n $version ]] || { echo "no image-version in $RECIPE" >&2; exit 2; }
repo=${base#ghcr.io/}
major=${version%%-*}                   # "45" from "45" or "45-20261220"

supported() { "$ROOT/files/scripts/lib/supported-kernels.sh" "$1"; }

# The moving tag must be readable; a registry failure here is an error, not a
# reason to pin.
kernel=$("$ROOT/scripts/base-image-kernel.sh" "$major")
if supported "$kernel"; then
  echo "$major"
  exit 0
fi
echo "$base:$major has kernel $kernel (unsupported); looking for a dated build" >&2

# All tags, following the registry's pagination, keeping only dated builds of
# this release: 45-YYYYMMDD or 45-YYYYMMDD.N.
token=$(curl -fsSL "https://ghcr.io/token?scope=repository:$repo:pull" | jq -r .token)
headers=$(mktemp)
trap 'rm -f "$headers"' EXIT
url="https://ghcr.io/v2/$repo/tags/list?n=1000"
dated=()
for (( page = 0; page < 200 && ${#url} > 0; page++ )); do
  body=$(curl -fsSL -D "$headers" -H "Authorization: Bearer $token" "$url")
  while IFS= read -r tag; do
    if [[ $tag =~ ^$major-[0-9]{8}(\.[0-9]+)?$ ]]; then dated+=("$tag"); fi
  done < <(jq -r '.tags[]?' <<<"$body")
  next=$(tr -d '\r' < "$headers" | sed -nE 's/^[Ll]ink: *<([^>]+)>; *rel="?next"?.*/\1/p' | tail -1)
  case $next in
    "")      url="" ;;
    http*)   url=$next ;;
    *)       url="https://ghcr.io$next" ;;
  esac
done

checked=0
while IFS= read -r tag; do
  [[ -n $tag ]] || continue
  (( checked++ < MAX_CANDIDATES )) || break
  k=$("$ROOT/scripts/base-image-kernel.sh" "$tag" 2>/dev/null) || continue
  echo "  $tag: kernel $k" >&2
  if supported "$k"; then
    echo "$tag"
    exit 0
  fi
done < <(printf '%s\n' "${dated[@]}" | sort -rV)

echo "no dated $base:$major-* build with a supported kernel (${#dated[@]} dated tags found)" >&2
exit 3
