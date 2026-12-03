# Task: pull TestFlight feedback daily

Goal: new TestFlight feedback and crashes become GitHub issues without the operator asking, so the issue lane picks them up. No child agents.

## Boundaries (all lanes)

Read `AGENTS.md` first; it applies to every agent here. No local builds (`xcodebuild`, `swift`, `node`, `bun`, docker), CI on `main` is the gate. Nothing private in commits, issues or comments. Never force-push, never rewrite history, never edit `project.yml`, never merge, update-branch or arm auto-merge on a release-please pull request (except the one release-watch step below). Never touch an issue labelled `needs-human`.

1. Lock: `mkdir "{{runDir}}/.lock"`; if it exists and is live, record `skipped` and stop. Remove it at the end.
2. Skip if `apple-portal.yml` already ran in the last 6 hours: `gh run list --workflow apple-portal.yml --limit 1 --json createdAt,status`. Record `skipped: ran <time>`.
3. Otherwise `gh workflow run apple-portal.yml --ref main`, then `gh run watch <id> --interval 30` on the run it started. A failed run: `gh run view <id> --log-failed`, record the cause in `summary.md`; do not retry.
4. Record in `summary.md` how many issues were filed since the run began (`gh issue list --search "created:>=<start date>"`).
