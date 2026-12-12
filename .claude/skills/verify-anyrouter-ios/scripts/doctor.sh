#!/usr/bin/env bash
# Read-only. Is it worth dispatching Verify UI right now? Prints facts, changes nothing.
# usage: doctor.sh
set -uo pipefail
repo=${REPO:-AnyRouterHQ/AnyRouterApp}
echo "== Verify UI workflow on the default branch"
gh workflow list --repo "$repo" | grep -i "verify ui" || echo "MISSING: gh workflow run cannot find it"
echo "== macOS runs in flight (verify-ui, screenshots, perf, e2e and model-smoke share one queue; a newer waiting run replaces an older waiting one)"
for status in in_progress queued; do
  gh run list --repo "$repo" --status "$status" --limit 10 --json databaseId,workflowName,headBranch -q '.[] | "\(.databaseId) \(.workflowName) \(.headBranch)"' | sed "s/^/$status: /"
done
echo "== last main CI (red means a journey failure may be a build failure)"
gh run list --repo "$repo" --workflow CI --branch main --limit 1 --json databaseId,conclusion,headSha -q '.[] | "\(.databaseId) \(.conclusion) \(.headSha[0:7])"'
echo "== last Verify UI runs and the step that failed"
gh run list --repo "$repo" --workflow verify-ui.yml --limit 3 --json databaseId,conclusion,event,headSha -q '.[] | "\(.databaseId) \(.conclusion) \(.event) \(.headSha[0:7])"' | while read -r id rest; do
  echo "$id $rest"
  gh run view "$id" --repo "$repo" --json jobs -q '.jobs[] | select(.conclusion == "failure") | .steps[] | select(.conclusion == "failure") | "  failed step: \(.name)"'
done
echo "== evidence artifacts still downloadable (retention 14 days)"
gh api "repos/$repo/actions/artifacts?name=verify-evidence&per_page=5" -q '.artifacts[] | select(.expired | not) | "run \(.workflow_run.id) \(.created_at) \(.size_in_bytes) bytes"'
