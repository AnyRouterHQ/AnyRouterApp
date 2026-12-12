#!/usr/bin/env bash
# Dispatch Verify UI on main and print the id of the run it started. It does not wait: read the result with fetch.sh.
# usage: run.sh <journey ids | all | none> [flows: UITests classes | all | none] [ipad: true | false]
set -euo pipefail
repo=${REPO:-AnyRouterHQ/AnyRouterApp}
journeys=${1:?journey ids, all or none}; flows=${2:-none}; ipad=${3:-false}
before=$(date -u +%Y-%m-%dT%H:%M:%SZ)
gh workflow run verify-ui.yml --repo "$repo" --ref main -f journeys="$journeys" -f flows="$flows" -f ipad="$ipad" >&2
for _ in 1 2 3 4 5 6; do
  sleep 5
  id=$(gh run list --repo "$repo" --workflow verify-ui.yml --branch main --event workflow_dispatch --limit 5 \
    --json databaseId,createdAt -q "[.[] | select(.createdAt >= \"$before\")] | sort_by(.createdAt) | last | .databaseId // empty")
  if [ -n "$id" ]; then echo "$id"; exit 0; fi
done
echo "dispatched, but no run showed up. List runs: gh run list --repo $repo --workflow verify-ui.yml" >&2
exit 1
