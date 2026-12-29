#!/usr/bin/env bash
# Install tools that ship as GitHub release archives rather than RPM repos.
# Each build takes the latest stable release, so the daily image tracks them.
#   - OpenAI Codex CLI -> /usr/bin/codex  (static musl binary)
#   - Quarto           -> /usr/lib/quarto, /usr/bin/quarto. Quarto's own RPM
#     installs into /opt and symlinks into /usr/local and ~/bin, which do not
#     survive on Fedora Atomic, so the tarball is used instead.
set -euo pipefail

WORK=/tmp/release-tools
mkdir -p "$WORK"
cd "$WORK"

fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }

# Tag of a repository's latest non-prerelease release, from the /releases/latest
# redirect (no API call, so no rate limit on shared CI runners).
latest_tag() {
  curl -fsSIL --retry 3 -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" \
    | sed -n 's#.*/releases/tag/##p'
}

# --- Codex CLI ---------------------------------------------------------------------
codex_tag=$(latest_tag openai/codex)
[[ -n $codex_tag ]] || { echo "could not resolve latest Codex release" >&2; exit 1; }
fetch "https://github.com/openai/codex/releases/download/$codex_tag/codex-x86_64-unknown-linux-musl.tar.gz" codex.tar.gz
tar -xzf codex.tar.gz
install -Dm755 codex-x86_64-unknown-linux-musl /usr/bin/codex
echo "Installed Codex CLI $codex_tag: $(/usr/bin/codex --version 2>/dev/null || echo '?')"

# --- Quarto ------------------------------------------------------------------------
quarto_tag=$(latest_tag quarto-dev/quarto-cli)        # v1.11.10
qv=${quarto_tag#v}
[[ $qv =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "unexpected Quarto tag: $quarto_tag" >&2; exit 1; }
fetch "https://github.com/quarto-dev/quarto-cli/releases/download/$quarto_tag/quarto-$qv-linux-amd64.tar.gz" quarto.tar.gz
mkdir quarto
tar -xzf quarto.tar.gz -C quarto --strip-components=1
[[ -x quarto/bin/quarto ]] || { echo "unexpected Quarto archive layout" >&2; exit 1; }
rm -rf /usr/lib/quarto
mv quarto /usr/lib/quarto
ln -sf ../lib/quarto/bin/quarto /usr/bin/quarto
echo "Installed Quarto $qv: $(/usr/bin/quarto --version 2>/dev/null || echo '?')"

cd /
rm -rf "$WORK"
