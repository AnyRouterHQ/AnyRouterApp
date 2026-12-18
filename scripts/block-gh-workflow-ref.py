#!/usr/bin/env python3
"""Claude Code PreToolUse hook (matcher Bash): block `gh workflow run` unless it targets main.

AGENTS.md (Workflow): dispatch perf/screenshots/verify on main only. Reads the hook JSON on stdin;
exit 2 with a message on stderr blocks the call, exit 0 allows it.
"""
import json
import re
import shlex
import subprocess
import sys

RULE = (
    "AGENTS.md Workflow: \"Don't dispatch CI, screenshots, perf or verify runs on your own branches to check work; "
    "push to main and read its build. Dispatch perf/screenshots/verify on main only when you need their output, one at a time.\""
)


def ref_of(words):
    for i, w in enumerate(words):
        if w in ("--ref", "-r") and i + 1 < len(words):
            return words[i + 1]
        if w.startswith("--ref="):
            return w[len("--ref="):]
        if re.fullmatch(r"-r.+", w) and not w.startswith("--"):
            return w[2:].lstrip("=")
    return None


def current_branch(cwd):
    try:
        out = subprocess.run(["git", "-C", cwd or ".", "branch", "--show-current"],
                             capture_output=True, text=True, timeout=5)
        return out.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def main():
    data = json.load(sys.stdin)
    command = (data.get("tool_input") or {}).get("command") or ""
    for segment in re.split(r"&&|\|\||[;|\n]", command):
        try:
            words = shlex.split(segment)
        except ValueError:
            words = segment.split()
        for i in range(len(words) - 2):
            if words[i:i + 3] == ["gh", "workflow", "run"]:
                ref = ref_of(words[i + 3:])
                if ref is None:
                    branch = current_branch(data.get("cwd"))
                    if branch != "main":
                        print(f"Blocked: gh workflow run without --ref on branch '{branch or 'unknown'}'. Pass --ref main. {RULE}",
                              file=sys.stderr)
                        return 2
                elif ref != "main":
                    print(f"Blocked: gh workflow run --ref {ref}. Only main may be dispatched. {RULE}", file=sys.stderr)
                    return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
