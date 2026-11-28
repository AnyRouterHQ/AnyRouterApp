#!/usr/bin/env python3
"""Lists the added lines the coverage gate will hold to 100%: in Core/ and Features/*Logic.swift, every added line with a
`??` fallback, a closure, a branch or a ternary. Each one needs a test that runs it; a fallback that can never run is
dead code to delete. Run before a push (CI is the only build).

Usage: scripts/coverage-preflight.py [<git diff range>]   default: the staged changes
"""
import re
import subprocess
import sys

GATED = re.compile(r"^(Core/.*\.swift|Features/.*Logic\.swift)$")
RISKY = [
    ("?? fallback", re.compile(r"\?\?")),
    ("closure", re.compile(r"\{\s*(\$\d|\[|[A-Za-z_][\w, ]*\s+in\b|\(\w)")),
    ("branch", re.compile(r"\b(if|guard|else|case|catch)\b")),
    ("ternary", re.compile(r"\s\?\s.+\s:\s")),
    ("short-circuit", re.compile(r"&&|\|\|")),
]


def main() -> int:
    range_args = sys.argv[1:] or ["--cached"]
    diff = subprocess.run(["git", "diff", "-U0", *range_args], capture_output=True, text=True, check=True).stdout
    path, line_no, found = None, 0, 0
    for line in diff.splitlines():
        if line.startswith("+++ "):
            name = line[6:] if line.startswith("+++ b/") else None
            path = name if name and GATED.match(name) else None
        elif line.startswith("@@"):
            line_no = int(re.search(r"\+(\d+)", line).group(1))
        elif line.startswith("+") and path:
            code = line[1:].split("//")[0]
            kinds = [kind for kind, pattern in RISKY if pattern.search(code)]
            if kinds:
                print(f"{path}:{line_no}: {', '.join(kinds)}: {code.strip()}")
                found += 1
            line_no += 1
    print(f"{found} gated line(s) to cover", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
