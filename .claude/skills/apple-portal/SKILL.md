---
name: apple-portal
description: Pull TestFlight crashes, tester feedback, and diagnostic signatures from App Store Connect and file a GitHub issue for each new one. Use when a TestFlight crash is reported, when asked to check the Apple portal, or when the apple-portal workflow runs.
---

# Apple portal

TestFlight crashes and tester notes live in App Store Connect, not in the repo. The script reads them. The workflow files an issue per new id. A crash that is already an issue is left alone.

## Run

The key is the same one TestFlight uses (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64`). How to set it is in `docs/testflight.md`. Do not print the key, and do not commit a `.p8`.

```sh
python3 scripts/apple_portal.py                 # print the report
python3 scripts/apple_portal.py --file-issues   # also open a GitHub issue per new id, and add a missing crash log
python3 -I -m unittest discover -s scripts/tests -p 'test_apple_portal.py'   # the script's tests
```

Without `--file-issues` nothing is written to GitHub and no crash log is fetched.

`skipped: App Store Connect key is not set` means the key is absent. That is not a crash in the app.

The GitHub Actions workflow `apple-portal.yml` runs this with `--file-issues` every day at 06:17 UTC, and when someone starts it from the Actions tab. Do not start a second run while one is in progress. One run at a time.

## What gets filed

Each issue body starts with `apple-portal-id: <id>`. That line is the dedupe key. Kinds:

- `crash` — a tester submitted a crash (`betaFeedbackCrashSubmissions`)
- `feedback` — a tester note that is not a crash (`betaFeedbackScreenshotSubmissions`)
- `diagnostic` — a hang, disk write or launch backtrace of one of the newest five builds (`/v1/builds/{id}/diagnosticSignatures`; Apple has no such list for an app). Its id comes from the backtrace, so the same one in a later build is not filed again. Apple lists them only once enough people use a build.

Tester email and name are removed before the report is printed and before the issue is written. Do not add them back.

## Crash log

A `crash` issue also carries the build (`GET /v1/builds/{id}` with its pre-release version, so `0.1.2 (45)`) and the crash log (`GET /v1/betaFeedbackCrashSubmissions/{id}/crashLog`, the text is `data.attributes.logText`). The issue gets the exception type and codes, the termination reason, the `Triggered by` line, and the first 30 frames of the crashed thread. Emails, IP addresses, user names in `/Users` and `/home` paths, and app container ids under `/var/mobile` are replaced before anything is written, because the repo is public. The body is capped.

The issue body (or the comment) has the line `apple-portal-crash-log: attached`. A crash issue filed before this existed, or filed while Apple had no log yet, gets the log as one comment on the next run, and only if neither the body nor a comment has that line. Running twice never comments twice. If Apple still has no log, the run prints `crash detail failed: …` and tries again the next day.

## Screenshots

A feedback row carries signed, short-lived screenshot urls. The run downloads them to `APPLE_PORTAL_SHOTS_DIR` (named `<id>-N.ext`) and the workflow encrypts them with age to the public recipient in `.github/apple-portal-shots.age-recipient` and uploads only `shots.tar.age` as the `apple-portal-screenshots` artifact (7 days). The repo is public, so a plain artifact would be world-readable. The issue body, or one comment on an issue filed before this existed, gets the line `apple-portal-screenshots: N file(s) in workflow run …`. That line is the dedupe key. The urls are never written to an issue. Run `scripts/decrypt-portal-shots.sh <run> <dir>` to download and decrypt it with the private key at `~/.config/anyrouter-app/apple-portal.key` (never commit or print it), then read the images. Screenshots can show tester content, so do not re-post them.

## When a crash comes in

Read the issue. Match the stack to the current code. Fix the cause and add a test that fails if that cause comes back. The 0.1.2 TestFlight build crashes at launch when the download banner is on screen, because the banner was outside the shell environment (`RootView`, `DownloadProgressBanner`). A build after that fix does not need a second workaround.

An endpoint that returns an error is a line in the report (`endpoint failed: …`). Read that line before deciding the portal is empty.
