#!/usr/bin/env bash
# Where a test process crashed: the crash lines of the xcodebuild log $1, and the tests that had started and not ended in a
# process that never wrote its end line, the last one first. A crash can also come from work that a finished test left
# behind, so the lines before a fatal error are shown too. Prints nothing when no process crashed.
set -euo pipefail
log="$1"

grep -n -B 3 -E "Fatal error|Test crashed|Restarting after unexpected exit" "$log" | cut -c1-500 | head -60 || true
awk '
  function report(    i, shown) {
    if (!running) return
    for (i = count; i > 0 && shown < 10; i--) if (open[names[i]] > 0) {
      if (!shown++) print "Started without ending, the last one first:"
      print "  " names[i]
      open[names[i]]--
    }
  }
  function name(line) {
    sub(/^[^ ]+ Test /, "", line)
    sub(/ (started\.|passed after|failed after|skipped).*$/, "", line)
    sub(/ with [0-9]+ test cases?$/, "", line)
    return line
  }
  / Test run started\./ { report(); split("", open); split("", names); count = 0; running = 1; next }
  / Test run with [0-9]+ tests? / { running = 0; next }
  /^[^ ]+ Test case passing / { next }
  /^[^ ]+ Test .* started\.$/ { names[++count] = name($0); open[names[count]]++; next }
  /^[^ ]+ Test .* (passed after|failed after|skipped)/ { open[name($0)]-- }
  END { report() }
' "$log"
