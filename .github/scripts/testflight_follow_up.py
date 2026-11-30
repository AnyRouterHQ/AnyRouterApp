#!/usr/bin/env python3
"""Decide whether a TestFlight run opens a follow-up issue or closes one.

An agent picks up an open issue. A later successful upload closes that issue.
"""

import json
import sys


def action(phase: str) -> str:
    if phase in {"failed", "skipped"}:
        return "open"
    if phase == "uploaded":
        return "close"
    return "none"


def issue_title(tag: str) -> str:
    return f"testflight: upload needs a follow-up for {tag}"


def marker(tag: str) -> str:
    return f"testflight-follow-up: {tag}"


def issue_body(tag: str, phase: str, run_url: str, build: str) -> str:
    return "\n".join([
        "agent: pickup",
        "",
        f"The TestFlight workflow for `{tag}` did not leave a build testers can install.",
        f"Phase: {phase}",
        f"Build: {build or 'not assigned'}",
        f"Run: {run_url}",
        "",
        "What to do:",
        "1. Read the failed steps on that run. Do not print signing keys or tester emails.",
        "2. Fix the cause in this repo.",
        f"3. Re-run the TestFlight workflow on the same tag `{tag}`.",
        "4. When this workflow reports Uploaded, it closes this issue.",
        "",
        marker(tag),
        "",
    ])


def open_issue_number(issues: list, tag: str) -> int | None:
    needle = marker(tag)
    for issue in issues:
        if needle in (issue.get("body") or ""):
            return issue["number"]
    return None


def main() -> int:
    command = sys.argv[1]
    if command == "action":
        print(action(sys.argv[2]))
        return 0
    if command == "title":
        print(issue_title(sys.argv[2]))
        return 0
    if command == "body":
        tag, phase, run_url, build = sys.argv[2:6]
        sys.stdout.write(issue_body(tag, phase, run_url, build))
        return 0
    if command == "find":
        tag = sys.argv[2]
        number = open_issue_number(json.load(sys.stdin), tag)
        if number is not None:
            print(number)
        return 0
    print(f"unknown command {command}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
