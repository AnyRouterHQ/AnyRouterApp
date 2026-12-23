#!/usr/bin/env bash
# Fast checks that catch the compile breaks seen on main without Xcode:
# Swift files that share a name (Xcode: "Filename used twice") and test files that
# declare a type named like a Swift Testing type.
set -euo pipefail
cd "$(dirname "$0")/.."
fail=0
# One target per group; names only have to be unique inside a target.
for group in "App Core Design Engines Features Shared Controls Share" "Tests" "UITests"; do
  # shellcheck disable=SC2086
  dups=$(git ls-files -- $(printf '%s/*.swift ' $group) | xargs -n1 basename 2>/dev/null | sort | uniq -d)
  for d in $dups; do
    # shellcheck disable=SC2086
    echo "::error::Swift file name used twice in one target: $(git ls-files -- $(printf '%s/*.swift ' $group) | grep "/$d$" | tr '\n' ' ')"
    fail=1
  done
done
if git grep -n -E '^(public |internal |private |fileprivate )?(struct|class|enum|actor) (Attachment|Test|Tag|Issue|Trait|Confirmation)\b' -- '*.swift' >/dev/null; then
  git grep -n -E '^(public |internal |private |fileprivate )?(struct|class|enum|actor) (Attachment|Test|Tag|Issue|Trait|Confirmation)\b' -- '*.swift' | sed 's/^/::error::type name clashes with Swift Testing: /'
  fail=1
fi
# Swift Testing: a #require inside another #require's argument fails with "recursive expansion of macro".
if git grep -n -E '#require\([^)]*#require\(' -- 'Tests/*.swift' 'UITests/*.swift' >/dev/null; then
  git grep -n -E '#require\([^)]*#require\(' -- 'Tests/*.swift' 'UITests/*.swift' | sed 's/^/::error::nested #require, split it into a let: /'
  fail=1
fi
# Swift Testing: #expect with nothing but a call that takes a key path fails with "call can throw, but it is not marked with 'try'"
# (allSatisfy and the like rethrow). Next to an operator, or with a closure, it compiles.
if ! python3 -I - <<'PY'
import re, subprocess
group = r"\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)"
lone = re.compile(r"#expect\(\s*(?!try\b)(?:[^()=&|<>+?]|" + group + r")*\(\s*(?:\w+:\s*)?\\\.[\w.]+\s*\)\s*[,)]")
found = 0
for path in subprocess.check_output(["git", "ls-files", "-z", "Tests/*.swift", "UITests/*.swift"], text=True).split("\0")[:-1]:
    text = open(path, encoding="utf-8").read()
    for match in lone.finditer(text):
        found = 1
        line = text.count("\n", 0, match.start()) + 1
        print(f"::error file={path},line={line}::key path call alone in #expect, move it into a let: {' '.join(match.group().split())}")
raise SystemExit(found)
PY
then
  fail=1
fi
# A prominent button draws its label in a fixed light color, which vanishes on the mono accent in dark mode. Every file with
# one must put .prominentLabel() on the label (Design/AccentForeground.swift), or say why not with "// prominent-ok: <reason>".
for f in $(git grep -l -E '\.(borderedProminent|glassProminent)([^A-Za-z]|$)' -- 'App/*.swift' 'Core/*.swift' 'Design/*.swift' 'Engines/*.swift' 'Features/*.swift'); do
  if ! grep -q -E '\.prominentLabel\(\)|prominent-ok:' "$f"; then
    echo "::error file=$f::prominent button without .prominentLabel() on its label (white on white in dark mode). Add it, or a '// prominent-ok: <reason>' comment."
    fail=1
  fi
done
# Colors come from semantic system colors or Design/ARPalette.swift, not from literals. Exceptions are listed, with a
# reason each, in scripts/color-allowlist.txt ("path  # reason").
allowed=$(sed -e 's/#.*//' -e 's/[[:space:]]*$//' scripts/color-allowlist.txt | grep -v '^$' || true)
for f in $(git grep -l -E 'Color\(red:|Color\(hex|UIColor\(red:|\.foregroundColor\(' -- 'Features/*.swift'); do
  if ! grep -qxF "$f" <<< "$allowed"; then
    echo "::error file=$f::color literal or .foregroundColor( in Features. Use a semantic color or Design/ARPalette.swift, or list the file in scripts/color-allowlist.txt with a reason."
    fail=1
  fi
done
# A row's actions are in its long press menu (.rowActions, Design/RowActions.swift) and on a button in sight, never behind a
# swipe (.onDelete also adds one).
for f in $(git grep -l -E '\.swipeActions|\.onDelete\(' -- 'Features/*.swift'); do
  echo "::error file=$f::row action behind a swipe. Use .rowActions and a visible button."
  fail=1
done
# PresetStore.bundled is main-actor isolated; a test that calls it from a nonisolated suite does not compile (CI 47122467135, 47150995605).
for f in $(git grep -l 'PresetStore.bundled(' -- 'Tests/*.swift'); do
  if ! grep -q '@MainActor' "$f"; then
    echo "::error file=$f::calls PresetStore.bundled without @MainActor on the suite"
    fail=1
  fi
done
# A file that uses SwiftUI's types must import it: a rewrite once dropped the import and main stopped compiling (5794d92).
for f in $(git grep -l -E '^[^/]*(: View \{|some View|@State |@Environment\()' -- 'App/*.swift' 'Design/*.swift' 'Features/*.swift'); do
  if ! grep -q -E '^(@preconcurrency )?import SwiftUI' "$f"; then
    echo "::error file=$f::uses SwiftUI types without import SwiftUI"
    fail=1
  fi
done
# The app's two entitlement files differ by the Private Cloud Compute key only; Config/Base.xcconfig picks one.
if ! python3 -I - <<'PY'
import plistlib
base = plistlib.load(open("App/AnyRouter.entitlements", "rb"))
pcc = plistlib.load(open("App/AnyRouter-PCC.entitlements", "rb"))
same = all(pcc.get(key) == value for key, value in base.items())
extra = {key: value for key, value in pcc.items() if key not in base}
raise SystemExit(0 if same and extra == {"com.apple.developer.private-cloud-compute": True} else 1)
PY
then
  echo "::error file=App/AnyRouter-PCC.entitlements::must be App/AnyRouter.entitlements plus com.apple.developer.private-cloud-compute"
  fail=1
fi
# scripts/ux-owners.json names real files. A stale row otherwise shows only when ux-score.yml scores the next screenshots.
if ! python3 -I - <<'PY'
import json, os
rows = json.load(open("scripts/ux-owners.json", encoding="utf-8"))["owners"]
stale = [(row["match"], name) for row in rows for name in row["files"] if not os.path.exists(name)]
for match, name in stale:
    print(f"::error file=scripts/ux-owners.json::row {match!r} names a missing file: {name}. Point it at the file that owns the screen now.")
raise SystemExit(bool(stale))
PY
then
  fail=1
fi
# Tests use the in-memory credential store. A test file that reaches the real Keychain says why with "// keychain-ok: <reason>".
for f in $(git grep -l -E 'SecItem(Add|CopyMatching|Update|Delete)\(|SystemKeychain\(|KeychainStore\(service:' -- 'Tests/*.swift' 'UITests/*.swift'); do
  if ! grep -q 'keychain-ok:' "$f"; then
    echo "::error file=$f::test touches the real Keychain. Use KeychainStore(backing: InMemoryBacking()), or add '// keychain-ok: <reason>'."
    fail=1
  fi
done
# Never commit an Xcode project: XcodeGen generates it from project.yml.
if git ls-files | grep -q -E '\.xcodeproj(/|$)'; then
  git ls-files | grep -E '\.xcodeproj(/|$)' | sed 's/^/::error file=/; s/$/::generated *.xcodeproj is tracked/'
  fail=1
fi
# Public repo: no personal paths, IPv4 addresses (loopback and 0.0.0.0 are fine) or device UDIDs. Docs that show the rule, the
# tests that exercise address parsing, the changelog and data files are skipped.
skip=(':!AGENTS.md' ':!CLAUDE.md' ':!CHANGELOG.md' ':!scripts/source-check.sh' ':!scripts/tests' ':!Tests' ':!*.svg' ':!*.json' ':!*.pdf' ':!*.resolved')
if git grep -n -I -E '/Users/[A-Za-z]' -- . "${skip[@]}" | cut -c1-160 | sed 's/^/::error::personal path: /' | grep .; then fail=1; fi
if git grep -n -I -E '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' -- . "${skip[@]}" | grep -v -E '\b(127\.0\.0\.1|0\.0\.0\.0)\b' | cut -c1-160 | sed 's/^/::error::IPv4 address: /' | grep .; then fail=1; fi
if git grep -n -I -E '\b[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}\b|[Uu][Dd][Ii][Dd][^A-Za-z0-9]{1,4}[0-9A-Fa-f]{40}\b' -- . "${skip[@]}" ':!.github/release-please-config.json' | cut -c1-160 | sed 's/^/::error::device UDID: /' | grep .; then fail=1; fi
# Reference-app names (AGENTS.md "Open source"). The list lives in the FORBIDDEN_NAMES secret (comma-separated), so it is not in the
# repo. Only file names are printed, never the matched text.
if [ -z "${FORBIDDEN_NAMES:-}" ]; then
  echo "FORBIDDEN_NAMES is not set: skipping the forbidden-name check."
else
  IFS=',' read -r -a names <<< "$FORBIDDEN_NAMES"
  for n in "${names[@]}"; do
    n=$(printf '%s' "$n" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    [ -z "$n" ] && continue
    if { git grep -l -i -I -F -e "$n" || true; git ls-files | grep -i -F -e "$n" || true; } | sort -u | sed 's/^/::error file=/; s/$/::forbidden name (see FORBIDDEN_NAMES)/' | grep .; then fail=1; fi
  done
fi
exit $fail
