# Task: work PLAN.md nightly

Goal: the operator never has to ask "keep working and fix all". Each night, finish the top items of the plan and push them to `main`.

## Boundaries (all lanes)

Read `AGENTS.md` first; it applies to every agent here. No local builds (`xcodebuild`, `swift`, `node`, `bun`, docker), CI on `main` is the gate. Nothing private in commits, issues or comments. Never force-push, never rewrite history, never edit `project.yml`, never merge, update-branch or arm auto-merge on a release-please pull request (except the one release-watch step below). Never touch an issue labelled `needs-human`.

## Start

1. Lock: `mkdir "{{runDir}}/.lock"` (single-flight). If it exists and is live, record `skipped` and stop. Remove it at the end.
2. Read `PLAN.md` § Open work and the `IN PROGRESS` rows of `plans/README.md` (open each plan file). Skip items marked blocked, needing the operator, or needing a build or device to verify.
3. Take the top 2 or 3 items whose files sit in different top-level folders. One child, one worktree each (`herdr worktree create`, `--base origin/main`). Unsure about overlap means fewer.

## Child brief

Do exactly one item, following AGENTS.md (Swift 6, native first, tests for logic, UI tests with stable identifiers). Commit `type(scope): subject`, `git pull --rebase origin main`, `git push origin HEAD:main` (retry both if rejected). Delete the finished line from PLAN.md § Open work (and update its current-state text if behavior changed); update the plan file's status if it has one. Watch the `main` CI run for the commit; red because of your change means fix forward. Blocked or not confident: push nothing and report why.

## End

Write `summary.md` in `{{runDir}}`: per item, done with commit and run, or why not. Remove only the worktrees this run created. Release the lock.
