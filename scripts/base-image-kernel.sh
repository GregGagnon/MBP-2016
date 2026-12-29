#!/usr/bin/env bash
# Print the kernel version (ostree.linux label) of the recipe's base image,
# straight from the registry, without pulling it.
#
#   scripts/base-image-kernel.sh            # base-image:image-version from the recipe
#   scripts/base-image-kernel.sh <tag>      # same base image, another tag (e.g. 46, latest)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
RECIPE="$ROOT/recipes/recipe.yml"

base=$(sed -nE 's/^base-image: *([^ #]+).*/\1/p' "$RECIPE")
tag=${1:-$(sed -nE 's/^image-version: *([^ #]+).*/\1/p' "$RECIPE")}
[[ $base == ghcr.io/* ]] || { echo "only ghcr.io base images are supported: $base" >&2; exit 2; }
repo=${base#ghcr.io/}

token=$(curl -fsSL "https://ghcr.io/token?scope=repository:$repo:pull" | jq -r .token)
accept='application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json'
get() { curl -fsSL -H "Authorization: Bearer $token" -H "Accept: $accept" "$1"; }

manifest=$(get "https://ghcr.io/v2/$repo/manifests/$tag")
if jq -e '.manifests' >/dev/null <<<"$manifest"; then
  digest=$(jq -r '.manifests[] | select(.platform.architecture == "amd64") | .digest' <<<"$manifest" | head -1)
  manifest=$(get "https://ghcr.io/v2/$repo/manifests/$digest")
fi
config=$(jq -r .config.digest <<<"$manifest")
kernel=$(get "https://ghcr.io/v2/$repo/blobs/$config" | jq -r '.config.Labels["ostree.linux"] // empty')
[[ -n $kernel ]] || { echo "no ostree.linux label on $base:$tag" >&2; exit 1; }
echo "$kernel"
