#!/usr/bin/env bash
# Re-pin the release archives in files/local/release-tools.lock to the latest
# stable release of each tool, with the SHA-256 of the exact archive the image
# build downloads.
#
#   scripts/update-release-tools.sh     # rewrite the lock; review with `git diff`
#
# The digest is the one GitHub records for the release asset. For a release
# old enough to have none, the archive is downloaded and hashed instead.
# Needs `gh` (signed in, or GH_TOKEN set) and `jq`.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
LOCK="$ROOT/files/local/release-tools.lock"

# pin KEY REPO ASSET   (@VERSION@ in ASSET is the tag without its leading "v")
pin() {
  local key=$1 repo=$2 asset=$3 json tag digest url sha
  json=$(gh api "repos/$repo/releases/latest")
  tag=$(jq -r '.tag_name // empty' <<<"$json")
  [[ -n $tag ]] || { echo "no latest release for $repo" >&2; exit 1; }
  asset=${asset//@VERSION@/${tag#v}}
  url=$(jq -r --arg n "$asset" '.assets[] | select(.name == $n) | .browser_download_url' <<<"$json")
  [[ -n $url ]] || { echo "$repo $tag has no asset named $asset" >&2; exit 1; }
  digest=$(jq -r --arg n "$asset" '.assets[] | select(.name == $n) | .digest // empty' <<<"$json")
  if [[ $digest == sha256:* ]]; then
    sha=${digest#sha256:}
  else
    echo "$repo $tag: no recorded digest for $asset, hashing a download" >&2
    sha=$(curl -fsSL --retry 3 "$url" | sha256sum | cut -d' ' -f1)
  fi
  [[ $sha =~ ^[0-9a-f]{64}$ ]] || { echo "bad SHA-256 for $repo $asset: $sha" >&2; exit 1; }
  printf '%s_tag=%s\n%s_sha256=%s\n' "$key" "$tag" "$key" "$sha"
}

new=$(mktemp)
trap 'rm -f "$new"' EXIT
{
  grep '^#' "$LOCK"
  pin atuin  atuinsh/atuin         atuin-x86_64-unknown-linux-musl.tar.gz
  pin codex  openai/codex          codex-x86_64-unknown-linux-musl.tar.gz
  pin quarto quarto-dev/quarto-cli quarto-@VERSION@-linux-amd64.tar.gz
  pin sesh   joshmedeski/sesh      sesh_Linux_x86_64.tar.gz
  pin tealdeer tealdeer-rs/tealdeer tealdeer-linux-x86_64-musl
} > "$new"
cat "$new" > "$LOCK"
grep -v '^#' "$LOCK"
