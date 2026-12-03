# Task: fix one open issue an hour

A scheduled, single-flight pass. Each run pulls new TestFlight crashes and tester feedback into GitHub issues, then
fixes at most one open issue in one child worktree and lands it on `main` (trunk-based: the push is the merge).

## Hard boundaries

- Read `AGENTS.md` and `PLAN.md`. Their rules apply to every agent here: no local builds, CI on `main` is the gate,
  nothing private in commits, issues or comments.
- One issue per run, one child. Never two agents on one issue.
- Never merge a release-please pull request, never force-push, never rewrite history, never deploy or upload a build.
- Remove only the worktree this run created, and only after its work is on `main` or reported.

## Start

1. Take the lock: `mkdir "{{runDir}}/.lock"`. If it exists and its run is still live, record `skipped: already running`
   and stop. Remove it when the run ends.
2. Pull TestFlight crashes and screenshot feedback: `gh workflow run apple-portal.yml --ref main`, then one
   `gh run watch <id> --interval 30`. A failed pull is reported and the run goes on with the issues already filed.

## Pick

List open issues (`gh issue list --state open --limit 100 --json number,title,labels`). Skip any with the label
`autofix` (already tried) or `needs-human`, and any assigned to a person. Take the first by this order:
`crash(testflight)` titles, then `feedback(testflight)` titles, then the `bug` label, then the oldest.
If none is left, record `nothing to fix` and stop. Add the label `autofix` before spawning (create the labels
`autofix` and `needs-human` if missing).

## Fix

Create one worktree with `herdr worktree create` and `--base origin/main`, start the child agent in its root pane and
prompt it with `--wait`. The child's brief:

1. `gh issue view <n> --comments`, including screenshots and crash logs. Find the root cause in the code.
2. Fixable: fix it at the root, add or update a test where it is logic, update `PLAN.md` when behavior changes, and
   commit `fix(<scope>): <what> (fixes #<n>)`. `git pull --rebase origin main`, `git push origin HEAD:main`, retry
   both if rejected.
3. Watch the `main` CI run for that commit. Red because of the fix: fix forward in a new commit. Green: comment on the
   issue with the cause, the fix, the commit and the run, then close it.
4. Not fixable from code (needs information, duplicate, Apple-side, not confident): push nothing, comment what was
   found, add `needs-human`.

## End

Write `summary.md` in `{{runDir}}`: the issue, the outcome (fixed with commit and run, or needs-human with the
reason), and anything blocked. Release the lock.
