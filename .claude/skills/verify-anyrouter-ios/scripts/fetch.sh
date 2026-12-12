#!/usr/bin/env bash
# Download the verify-evidence artifact of a finished run and build journeys.md. Evidence lands in
# ${VERIFY_OUT:-$HOME/.cache/anyrouter-verify}/<run-id>, which nothing in this skill deletes.
# usage: fetch.sh <run-id>
set -euo pipefail
repo=${REPO:-AnyRouterHQ/AnyRouterApp}
run=${1:?run id}
state=$(gh run view "$run" --repo "$repo" --json status,conclusion -q '.status + " " + (.conclusion // "")')
case "$state" in completed*) ;; *) echo "run $run is $state, not finished. Try again later." >&2; exit 2 ;; esac
out="${VERIFY_OUT:-$HOME/.cache/anyrouter-verify}/$run"
mkdir -p "$out"
gh run download "$run" --repo "$repo" -n verify-evidence -D "$out"
# journeys.md in the artifact is the workflow's own report. report.md is this machine's rebuild of it.
python3 "$(dirname "$0")/journeys-report.py" "$out" > "$out/report.md"
echo "run $run: $state"
echo "evidence: $out"
sed -n 1,40p "$out/report.md"
