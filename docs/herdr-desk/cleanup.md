# Task: cleanup one folder weekly

Goal: the operator never has to ask "review, delete code, architect". Each run cleans exactly one folder, following `plans/007-architecture-and-deletion.md`.

## Boundaries (all lanes)

Read `AGENTS.md` first; it applies to every agent here. No local builds (`xcodebuild`, `swift`, `node`, `bun`, docker), CI on `main` is the gate. Nothing private in commits, issues or comments. Never force-push, never rewrite history, never edit `project.yml`, never merge, update-branch or arm auto-merge on a release-please pull request (except the one release-watch step below). Never touch an issue labelled `needs-human`.

1. Lock: `mkdir "{{runDir}}/.lock"`. If it exists and is live, record `skipped` and stop. Remove it at the end.
2. Read `plans/007-architecture-and-deletion.md` and the last 20 commits of `git log --oneline` for the pattern. Pick one folder under the app sources (or `Core/`, `Tests/`, `scripts/`) that no recent cleanup commit touched; record it in `{{runDir}}/folders.md` so the next run takes another.
3. One child, one worktree (`herdr worktree create`, `--base origin/main`). In that folder only: delete dead code (members nothing or only tests call, unused parameters, unused files), delete comments that restate the code, and collapse duplicated owners of one fact. Verify with `rg` that each deletion has no other user.
4. Never remove a feature or UI surface, never change behavior, never edit `project.yml`, no new abstractions. If a change is not provably behavior-neutral, leave it and list it in `summary.md`.
5. Commit `refactor(<scope>): <what>`, `git pull --rebase origin main`, `git push origin HEAD:main`. Watch the `main` CI run; red means fix forward or revert your own commit with a new commit. Run `scripts/native-ratchet.sh --update` only if the file's custom-UI count dropped.
6. Write `summary.md` in `{{runDir}}` (folder, deletions, leftovers). Remove only your worktree. Release the lock.
