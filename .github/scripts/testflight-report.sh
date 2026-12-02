#!/usr/bin/env bash
# Writes the TestFlight result onto the GitHub release for this tag, and comments
# on the merged release pull request. The changelog release-please wrote stays.
set -euo pipefail

: "${TAG:?}"
: "${PHASE:?}"
: "${GH_TOKEN:?}"
: "${GH_REPO:?}"

version="${TAG#v}"
sha="${SHA:-}"
short="${sha:0:7}"
run_url="${RUN_URL:-}"
build="${BUILD_NUMBER:-}"
repo_url="https://github.com/${GH_REPO}"
asc_url="https://appstoreconnect.apple.com/apps/6840879956/testflight/ios"
docs_url="${repo_url}/blob/${TAG}/docs/testflight.md"
release_url="${repo_url}/releases/tag/${TAG}"
commit_url="${repo_url}/commit/${sha}"

case "$PHASE" in
  started) status="Upload started" ;;
  uploaded) status="Uploaded" ;;
  failed) status="Failed" ;;
  skipped) status="Skipped" ;;
  cancelled) status="Cancelled" ;;
  *) echo "Unknown phase: $PHASE" >&2; exit 1 ;;
esac

changelog=""
if [ -f CHANGELOG.md ]; then
  changelog=$(python3 - "$version" << 'PY'
import pathlib, sys
version = sys.argv[1]
text = pathlib.Path("CHANGELOG.md").read_text()
start = text.find(f"## [{version}]")
if start < 0:
    sys.exit(0)
rest = text[start:]
nxt = rest.find("\n## [", 1)
print(rest[:nxt].strip() if nxt > 0 else rest.strip())
PY
)
fi

reason=""
if [ "$PHASE" = "failed" ] && [ -n "${RUN_ID:-}" ]; then
  reason=$(gh run view "$RUN_ID" --log-failed 2>/dev/null | python3 -c '
import sys
lines = [ln for ln in sys.stdin.read().splitlines() if "error:" in ln.lower() or "Provisioning profile" in ln]
print(lines[-1][-400:] if lines else "")
' || true)
fi

{
  echo "<!-- testflight-report -->"
  echo "## TestFlight"
  echo
  echo "**${status}.** Version \`${TAG}\`. Build \`${build:-not assigned yet}\`."
  if [ -n "$short" ]; then echo "Commit [\`${short}\`](${commit_url})."; fi
  echo
  echo "### Links"
  echo
  echo "- [This workflow run](${run_url})"
  echo "- [GitHub release](${release_url})"
  echo "- [TestFlight in App Store Connect](${asc_url}) for \`oneni.anyr.app\`"
  echo "- [How a build is shipped](${docs_url})"
  echo
  if [ -n "$changelog" ]; then
    echo "### Changelog"
    echo
    echo "$changelog"
    echo
  fi
  echo "### Upload"
  echo
  case "$PHASE" in
    started)
      echo "The Mac runner is archiving this tag and uploading it. This note is replaced when that finishes."
      ;;
    uploaded)
      echo "App Store Connect has the build. Once it is valid, the workflow adds it to the internal group and the external group, and writes What to Test from the changelog. External testers see it after Beta App Review. dSYMs are the artifact \`AnyRouter-dSYMs\` on the workflow run, kept 30 days."
      ;;
    failed)
      echo "The upload did not finish. The workflow run has the log."
      if [ -n "$reason" ]; then echo; echo "\`\`\`"; echo "$reason"; echo "\`\`\`"; fi
      echo
      echo "If the archive says the provisioning profile does not match \`com.apple.security.application-groups\`, check \`group.oneni.anyr.app\` on \`oneni.anyr.app\` and \`oneni.anyr.app.share\` in the developer portal, then run this workflow again on the same tag."
      ;;
    skipped)
      echo "The signing secrets are missing, so nothing was uploaded. \`docs/testflight.md\` lists them."
      ;;
    cancelled)
      echo "The upload was cancelled before it finished."
      ;;
  esac
  echo "<!-- /testflight-report -->"
} > /tmp/testflight-report.md

python3 - << 'PY'
from pathlib import Path
report = Path("/tmp/testflight-report.md").read_text().strip() + "\n"
start, end = "<!-- testflight-report -->", "<!-- /testflight-report -->"
raw = __import__("subprocess").check_output(
    ["gh", "release", "view", __import__("os").environ["TAG"], "--json", "body", "-q", ".body"],
    text=True,
)
body = raw
if start in body and end in body:
    pre, _, rest = body.partition(start)
    _, _, post = rest.partition(end)
    updated = pre.rstrip() + "\n\n" + report + post.lstrip("\n")
else:
    updated = body.rstrip() + "\n\n" + report
Path("/tmp/release-notes.md").write_text(updated)
PY

gh release edit "$TAG" --notes-file /tmp/release-notes.md

number=$(gh pr list --state merged --search "chore(main): release ${version} in:title" --json number --jq '.[0].number')
if [ -n "$number" ] && [ "$number" != "null" ]; then
  gh pr comment "$number" --body-file /tmp/testflight-report.md
fi

follow=$(python3 .github/scripts/testflight_follow_up.py action "$PHASE")
existing=$(gh issue list --state open --limit 50 --json number,body | python3 .github/scripts/testflight_follow_up.py find "$TAG")
if [ "$follow" = "open" ]; then
  if [ -z "$existing" ]; then
    python3 .github/scripts/testflight_follow_up.py body "$TAG" "$PHASE" "${run_url}" "${build}" > /tmp/testflight-issue.md
    gh issue create --title "$(python3 .github/scripts/testflight_follow_up.py title "$TAG")" --body-file /tmp/testflight-issue.md
  else
    gh issue comment "$existing" --body-file /tmp/testflight-report.md
  fi
elif [ "$follow" = "close" ] && [ -n "$existing" ]; then
  gh issue comment "$existing" --body "Upload succeeded for \`${TAG}\`. This follow-up is done."
  gh issue close "$existing" --reason completed
fi
