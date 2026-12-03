# Task: fix open issues, hourly

Goal: the operator never has to ask "fix all the tickets". Each run pulls tester feedback into issues, then fixes open issues, up to 3 at once when they touch different folders, and lands them on `main` (trunk-based: the push is the merge).

## Boundaries (all lanes)

Read `AGENTS.md` first; it applies to every agent here. No local builds (`xcodebuild`, `swift`, `node`, `bun`, docker), CI on `main` is the gate. Nothing private in commits, issues or comments. Never force-push, never rewrite history, never edit `project.yml`, never merge, update-branch or arm auto-merge on a release-please pull request (except the one release-watch step below). Never touch an issue labelled `needs-human`.

## Start

1. Lock: `mkdir "{{runDir}}/.lock"`. If it exists and its run is live, record `skipped: already running` and stop. Remove it at the end.
2. Create the labels `autofix` and `needs-human` if missing.
3. Retry sweep. For each open issue labelled `autofix` and not `needs-human` (none are in flight: this lane holds the lock): if `git log origin/main --grep "#<n>"` finds no commit, remove the label (`gh issue edit <n> --remove-label autofix`) so it is picked again. If it already has 3 attempt comments (see Fix) and still no commit, add `needs-human` instead and comment why.

## Pick

`gh issue list --state open --limit 100 --json number,title,labels,assignees`. Skip `autofix`, `needs-human`, and anything assigned to a person. Order: `crash(testflight)` titles, `feedback(testflight)` titles, the `bug` label, then oldest. Take the first; add more (up to 3 in total) only when each one's likely files sit in a different top-level folder from the others. Unsure means fewer. Add `autofix` to each before spawning. If none is left, record `nothing to fix` and stop.

## Fix

One worktree per issue (`herdr worktree create`, `--base origin/main`), one child agent in its root pane, prompt with `--wait`. Never two agents on one issue. Each child's brief:

1. `gh issue view <n> --comments`, including screenshots and crash logs. Find the root cause in the code.
2. Every attempt ends with a comment on the issue, even a failed one. Start it with `Autofix attempt:` then the cause found, or what was tried and why it stopped.
3. Fixable: fix at the root, add or update a test where it is logic, update `PLAN.md` if behavior changes, commit `fix(<scope>): <what> (fixes #<n>)`, `git pull --rebase origin main`, `git push origin HEAD:main` (retry both if rejected).
4. Watch the `main` CI run for that commit. Red because of the fix: fix forward. Only a green `main` run lets you close the issue, with the cause, commit and run in the comment. Never close without it.
5. Not fixable from code (needs information, duplicate, Apple-side, not confident): push nothing, comment what was found, add `needs-human`.

## End

Write `summary.md` in `{{runDir}}`: per issue, the outcome and the commit or reason. Remove only the worktrees this run created, after their work is on `main` or reported. Release the lock.
