# Task: release when ready (hourly)

Goal: the operator never has to ask "release it". Each run merges the 0.1.x release pull request when it is ready and makes sure the TestFlight upload that follows works. No child agents; do it yourself.

## Boundaries (all lanes)

Read `AGENTS.md` first; it applies to every agent here. No local builds (`xcodebuild`, `swift`, `node`, `bun`, docker), CI on `main` is the gate. Nothing private in commits, issues or comments. Never force-push, never rewrite history, never edit `project.yml`, never merge, update-branch or arm auto-merge on a release-please pull request (except the one release-watch step below). Never touch an issue labelled `needs-human`.

## Lock

`mkdir "{{runDir}}/.lock"`. If it exists and its run is live, record `skipped: already running` and stop. Remove it at the end.

## Release

1. Run `python3 scripts/release-ready.py`.
2. `NOT READY`: record the reason line in `summary.md` and stop. Never merge.
3. `READY`: merge only the pull request number it prints, exactly as AGENTS.md says: `gh pr merge <N> --squash`. Check first that its title is `chore(main): release 0.1.<x>` (patch bump only; if the version is not `0.1.x`, stop and record it). No `--auto`, no `update-branch`, never push a tag by hand.

## Watch the upload

After a merge, wait for the `v0.1.<x>` tag and its `testflight.yml` run (`gh run list --workflow testflight.yml --limit 3`, then `gh run watch <id> --interval 30`). Also check the latest `testflight.yml` run when this run merged nothing, in case the last one failed.

- Success: record the tag and run in `summary.md`.
- Failure: `gh run view <id> --log-failed`, name the failed step and cause. Find the open issue titled `TestFlight upload failed` (create it with that title if none); add one comment with the tag, run link and cause. Do not open a second issue for the same tag.
- Re-dispatch once only if the fix is already on the tag's commit (`git merge-base --is-ancestor <fix-commit> <tag>`) and the failure looks transient or fixed: `gh workflow run testflight.yml --ref <tag>`. One re-dispatch per tag; if the comment history shows one already, do not repeat. Otherwise leave the issue for the issue lane.

## End

Write `summary.md` in `{{runDir}}`: READY or NOT READY, the merge, the upload result. Release the lock.
