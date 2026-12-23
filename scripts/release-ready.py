#!/usr/bin/env python3
"""Say whether an agent should merge the open 0.1.x release.

Ready means a tester has something new, main's CI is green, and no TestFlight
upload is waiting or running. A green CI run does not upload by itself. Merging
the release pull request does.
"""

import json
import re
import subprocess
import sys

RELEASE_TITLE = re.compile(r"^chore\(main\): release (0\.1\.\d+)$")


def bullets(body: str) -> list[str]:
    """Feature and fix lines in a release-please pull request body."""
    found = []
    section = None
    for line in body.splitlines():
        if line.startswith("### "):
            section = line.removeprefix("### ").strip()
            continue
        if line.startswith("## "):
            section = None
            continue
        if section in {"Features", "Bug Fixes"} and line.strip().startswith("*"):
            found.append(line.strip())
    return found


def decide(title: str, body: str, ci: str, testflight: str) -> tuple[bool, str]:
    match = RELEASE_TITLE.match(title)
    if not match:
        return False, "This is not a 0.1.x release pull request."
    items = bullets(body)
    if not items:
        return False, "Nothing in Features or Bug Fixes for a tester to try."
    if ci != "success":
        return False, f"Main CI is {ci or 'missing'}. Wait until it is green."
    if testflight not in {"", "completed"}:
        return False, f"A TestFlight upload is {testflight.replace('_', ' ')}. Wait until it finishes."
    noun = "change" if len(items) == 1 else "changes"
    return True, f"{len(items)} {noun} are on main, CI is green, and TestFlight is idle."


def gh_json(args: list[str]):
    raw = subprocess.check_output(["gh", *args], text=True)
    return json.loads(raw) if raw.strip() else None


def main() -> int:
    pulls = gh_json([
        "pr", "list", "--state", "open", "--limit", "20",
        "--json", "number,title,body,headRefName",
    ])
    release = next((pr for pr in pulls if pr["headRefName"].startswith("release-please--") and RELEASE_TITLE.match(pr["title"])), None)
    if release is None:
        print("NOT READY")
        print("No open 0.1.x release pull request.")
        return 1
    ci_runs = gh_json([
        "run", "list", "--workflow", "ci.yml", "--branch", "main", "--limit", "1",
        "--json", "status,conclusion,databaseId,url",
    ])
    ci = ""
    if ci_runs:
        ci = "in_progress" if ci_runs[0]["status"] != "completed" else (ci_runs[0]["conclusion"] or "")
    tf_runs = gh_json([
        "run", "list", "--workflow", "testflight.yml", "--limit", "20",
        "--json", "status",
    ])
    # Each tag uploads on its own, so an older upload can still wait after a newer one finished.
    testflight = next((run["status"] for run in tf_runs or [] if run["status"] != "completed"), "")
    ready, reason = decide(release["title"], release["body"], ci, testflight)
    print("READY" if ready else "NOT READY")
    print(f"Pull request {release['number']}: {release['title']}")
    print(reason)
    if ready:
        print(f"Squash-merge with: gh pr merge {release['number']} --squash")
    return 0 if ready else 1


if __name__ == "__main__":
    sys.exit(main())
