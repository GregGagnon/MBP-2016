#!/usr/bin/env bash
# Install tools that ship as GitHub release archives rather than RPM repos.
#   - atuin            -> /usr/bin/atuin  (static musl binary). Fedora's package
#     stays on 18.12, which Atuin Hub accounts can no longer sync with.
#   - OpenAI Codex CLI -> /usr/bin/codex  (static musl binary)
#   - Quarto           -> /usr/lib/quarto, /usr/bin/quarto. Quarto's own RPM
#     installs into /opt and symlinks into /usr/local and ~/bin, which do not
#     survive on Fedora Atomic, so the tarball is used instead.
#   - sesh (tmux session manager) -> /usr/bin/sesh  (static Go binary)
#   - tealdeer (tldr client)      -> /usr/bin/tldr  (static musl binary; not
#     packaged for Fedora)
#
# The release tag and the archive's SHA-256 are pinned in
# files/local/release-tools.lock. A build never takes "latest": a new release
# reaches the image only through a reviewed change to that file (see
# scripts/update-release-tools.sh), and a tampered or truncated download fails
# the build instead of being installed.
set -euo pipefail

FILES=$(cd "$(dirname "$0")/.." && pwd)
LOCK="$FILES/local/release-tools.lock"
WORK=/tmp/release-tools
mkdir -p "$WORK"
cd "$WORK"

# Value of a key in the lock file; the build stops if it is missing.
pinned() {
  local value
  value=$(sed -n "s/^$1=//p" "$LOCK")
  [[ -n $value ]] || { echo "$1 is not set in files/local/release-tools.lock; run scripts/update-release-tools.sh" >&2; exit 1; }
  echo "$value"
}

# fetch_verified URL FILE SHA256
fetch_verified() {
  curl -fsSL --retry 3 -o "$2" "$1"
  echo "$3  $2" | sha256sum -c --quiet \
    || { echo "checksum mismatch for $1 (expected $3)" >&2; exit 1; }
}

# --- atuin -------------------------------------------------------------------------
atuin_tag=$(pinned atuin_tag)
atuin_sha256=$(pinned atuin_sha256)
fetch_verified \
  "https://github.com/atuinsh/atuin/releases/download/$atuin_tag/atuin-x86_64-unknown-linux-musl.tar.gz" \
  atuin.tar.gz "$atuin_sha256"
mkdir atuin
tar -xzf atuin.tar.gz -C atuin --strip-components=1
[[ -x atuin/atuin ]] || { echo "unexpected atuin archive layout" >&2; exit 1; }
install -Dm755 atuin/atuin /usr/bin/atuin
# The archive has no completions; the binary writes its own.
mkdir -p /usr/share/zsh/site-functions /usr/share/bash-completion/completions
/usr/bin/atuin gen-completions --shell zsh > /usr/share/zsh/site-functions/_atuin
/usr/bin/atuin gen-completions --shell bash > /usr/share/bash-completion/completions/atuin
echo "Installed atuin $atuin_tag: $(/usr/bin/atuin --version 2>/dev/null || echo '?')"

# --- Codex CLI ---------------------------------------------------------------------
codex_tag=$(pinned codex_tag)
codex_sha256=$(pinned codex_sha256)
fetch_verified \
  "https://github.com/openai/codex/releases/download/$codex_tag/codex-x86_64-unknown-linux-musl.tar.gz" \
  codex.tar.gz "$codex_sha256"
tar -xzf codex.tar.gz
install -Dm755 codex-x86_64-unknown-linux-musl /usr/bin/codex
echo "Installed Codex CLI $codex_tag: $(/usr/bin/codex --version 2>/dev/null || echo '?')"

# --- Quarto ------------------------------------------------------------------------
quarto_tag=$(pinned quarto_tag)                        # v1.11.10
quarto_sha256=$(pinned quarto_sha256)
qv=${quarto_tag#v}
[[ $qv =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "unexpected Quarto tag: $quarto_tag" >&2; exit 1; }
fetch_verified \
  "https://github.com/quarto-dev/quarto-cli/releases/download/$quarto_tag/quarto-$qv-linux-amd64.tar.gz" \
  quarto.tar.gz "$quarto_sha256"
mkdir quarto
tar -xzf quarto.tar.gz -C quarto --strip-components=1
[[ -x quarto/bin/quarto ]] || { echo "unexpected Quarto archive layout" >&2; exit 1; }
rm -rf /usr/lib/quarto
mv quarto /usr/lib/quarto
ln -sf ../lib/quarto/bin/quarto /usr/bin/quarto
echo "Installed Quarto $qv: $(/usr/bin/quarto --version 2>/dev/null || echo '?')"

# --- sesh --------------------------------------------------------------------------
sesh_tag=$(pinned sesh_tag)
sesh_sha256=$(pinned sesh_sha256)
fetch_verified \
  "https://github.com/joshmedeski/sesh/releases/download/$sesh_tag/sesh_Linux_x86_64.tar.gz" \
  sesh.tar.gz "$sesh_sha256"
mkdir sesh
tar -xzf sesh.tar.gz -C sesh
[[ -x sesh/sesh ]] || { echo "unexpected sesh archive layout" >&2; exit 1; }
install -Dm755 sesh/sesh /usr/bin/sesh
[[ -f sesh/share/man/man1/sesh.1 ]] && install -Dm644 sesh/share/man/man1/sesh.1 /usr/share/man/man1/sesh.1
echo "Installed sesh $sesh_tag: $(/usr/bin/sesh --version 2>/dev/null || echo '?')"

# --- tealdeer ----------------------------------------------------------------------
# The release asset is the bare binary, not an archive.
tealdeer_tag=$(pinned tealdeer_tag)
tealdeer_sha256=$(pinned tealdeer_sha256)
fetch_verified \
  "https://github.com/tealdeer-rs/tealdeer/releases/download/$tealdeer_tag/tealdeer-linux-x86_64-musl" \
  tldr "$tealdeer_sha256"
install -Dm755 tldr /usr/bin/tldr
echo "Installed tealdeer $tealdeer_tag: $(/usr/bin/tldr --version 2>/dev/null || echo '?')"

cd /
rm -rf "$WORK"
