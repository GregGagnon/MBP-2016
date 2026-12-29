#!/usr/bin/env bash
# Used by .github/workflows/upstream-watch.yml: turn the working-tree changes
# under the given paths into a pull request, and start a test build of it.
#
#   scripts/ci-propose.sh BRANCH TITLE BODY_FILE PATH...
#
# The pull request targets the branch the workflow ran on. The proposal lives
# on one fixed BRANCH, force-pushed: an open pull request is updated in place.
# Nothing happens when the paths are unchanged, or when BRANCH already carries
# exactly this content (so a proposal you closed is not reopened every day).
# Needs GH_TOKEN with contents, pull-requests and actions write permission.
set -euo pipefail

branch=$1 title=$2 body=$3
shift 3
base=${GITHUB_REF_NAME:?run from GitHub Actions}
note() { echo "$*" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"; }

git add -A -- "$@"
if git diff --cached --quiet -- "$@"; then
  note "Nothing to propose on \`$branch\`."
  exit 0
fi
if git fetch --quiet origin "$branch" 2>/dev/null && git diff --cached --quiet FETCH_HEAD -- "$@"; then
  note "Branch \`$branch\` already carries this change."
  exit 0
fi

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git checkout --quiet -B "$branch"
git commit --quiet -m "$title"
git push --quiet --force origin "$branch"

if gh pr view "$branch" --json state --jq .state 2>/dev/null | grep -qx OPEN; then
  gh pr edit "$branch" --title "$title" --body-file "$body"
else
  gh pr create --head "$branch" --base "$base" --title "$title" --body-file "$body"
fi

# Pushes and pull requests made with GITHUB_TOKEN do not trigger other
# workflows, but workflow_dispatch does: build the branch so the pull request
# can be tried (published as :br-BRANCH-<fedora version>).
gh workflow run build.yml --ref "$branch"
note "Proposed \`$branch\`: $title"
