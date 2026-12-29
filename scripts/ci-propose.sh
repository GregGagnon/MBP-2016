#!/usr/bin/env bash
# Used by .github/workflows/upstream-watch.yml: turn the working-tree changes
# under the given paths into a pull request, and start a test build of it.
#
#   scripts/ci-propose.sh BRANCH TITLE BODY_FILE PATH...
#
# The pull request targets the branch the workflow ran on. The proposal lives
# on one fixed BRANCH; an open pull request is updated in place. Nothing
# happens when the paths are unchanged, or when BRANCH already carries exactly
# this content (so a proposal you closed is not reopened every day).
#
# This repository's branch rules require signed commits and forbid force
# pushes, on every branch. A commit made with `git commit` on the runner is
# unsigned, so the commit is created through the GitHub API instead, which
# signs it. An existing BRANCH is never rewritten: the new commit is added on
# top of it, with the base branch as second parent, so the update is a
# fast-forward and the pull request still shows only the proposed change.
#
# Needs GH_TOKEN with contents, pull-requests and actions write permission.
set -euo pipefail

branch=$1 title=$2 body=$3
shift 3
base=${GITHUB_REF_NAME:?run from GitHub Actions}
repo=${GITHUB_REPOSITORY:?run from GitHub Actions}
note() { echo "$*" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"; }
is_sha() { [[ $1 =~ ^[0-9a-f]{40}$ ]]; }

git add -A -- "$@"
if git diff --cached --quiet -- "$@"; then
  note "Nothing to propose on \`$branch\`."
  exit 0
fi
tip=""
if git fetch --quiet origin "$branch" 2>/dev/null; then
  tip=$(git rev-parse FETCH_HEAD)
  if git diff --cached --quiet FETCH_HEAD -- "$@"; then
    note "Branch \`$branch\` already carries this change."
    exit 0
  fi
fi

# --- the tree: the checked-out commit plus the staged changes ---------------------
base_sha=$(git rev-parse HEAD)
entries='[]'
payload=$(mktemp)
trap 'rm -f "$payload"' EXIT
while IFS= read -r -d '' status && IFS= read -r -d '' path; do
  if [[ $status == D ]]; then
    entry=$(jq -nc --arg p "$path" '{path: $p, mode: "100644", type: "blob", sha: null}')
  else
    mode=$(git ls-files -s -- "$path" | cut -d' ' -f1)
    { printf '{"encoding":"base64","content":"'; git cat-file blob ":$path" | base64 -w0; printf '"}'; } > "$payload"
    sha=$(gh api "repos/$repo/git/blobs" --input "$payload" --jq .sha)
    [[ $sha == "$(git rev-parse ":$path")" ]] || { echo "uploaded blob for $path does not match the local file" >&2; exit 1; }
    entry=$(jq -nc --arg p "$path" --arg m "$mode" --arg s "$sha" '{path: $p, mode: $m, type: "blob", sha: $s}')
  fi
  entries=$(jq -c --argjson e "$entry" '. + [$e]' <<<"$entries")
done < <(git diff --cached --name-status --no-renames -z -- "$@")

tree=$(jq -n --arg base "$(git rev-parse 'HEAD^{tree}')" --argjson tree "$entries" '{base_tree: $base, tree: $tree}' \
  | gh api "repos/$repo/git/trees" --input - --jq .sha)
# The index holds the checked-out commit plus the staged paths, so its tree is
# what GitHub must have built.
[[ $tree == "$(git write-tree)" ]] || { echo "tree built by the API ($tree) differs from the local one" >&2; exit 1; }

# --- signed commit, fast-forward of BRANCH ----------------------------------------
parents=$(jq -nc --arg b "$base_sha" --arg t "$tip" 'if $t == "" or $t == $b then [$b] else [$t, $b] end')
commit=$(jq -n --arg m "$title" --arg t "$tree" --argjson p "$parents" '{message: $m, tree: $t, parents: $p}' \
  | gh api "repos/$repo/git/commits" --input - --jq .sha)
is_sha "$commit" || { echo "commit was not created: $commit" >&2; exit 1; }
if [[ -n $tip ]]; then
  gh api -X PATCH "repos/$repo/git/refs/heads/$branch" -f sha="$commit" -F force=false --silent
else
  gh api "repos/$repo/git/refs" -f ref="refs/heads/$branch" -f sha="$commit" --silent
fi

if gh pr view "$branch" --json state --jq .state 2>/dev/null | grep -qx OPEN; then
  gh pr edit "$branch" --title "$title" --body-file "$body"
else
  gh pr create --head "$branch" --base "$base" --title "$title" --body-file "$body"
fi

# Pushes and pull requests made with GITHUB_TOKEN do not trigger other
# workflows, but workflow_dispatch does: build the branch so the pull request
# can be tried (published as :br-BRANCH-<fedora version>).
gh workflow run build.yml --ref "$branch"
note "Proposed \`$branch\` (${commit:0:7}): $title"
