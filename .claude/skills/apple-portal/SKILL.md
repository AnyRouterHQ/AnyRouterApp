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
python3 scripts/apple_portal.py --file-issues   # also open a GitHub issue per new id
```

`skipped: App Store Connect key is not set` means the key is absent. That is not a crash in the app.

The GitHub Actions workflow `apple-portal.yml` runs this with `--file-issues` every day at 06:17 UTC, and when someone starts it from the Actions tab. Do not start a second run while one is in progress. One run at a time.

## What gets filed

Each issue body starts with `apple-portal-id: <id>`. That line is the dedupe key. Kinds:

- `crash` — a tester submitted a crash (`betaFeedbackCrashSubmissions`)
- `feedback` — a tester note that is not a crash (`betaFeedbacks`)
- `diagnostic` — a signature from the diagnostics log (`diagnosticSignatures`)

Tester email and name are removed before the report is printed and before the issue is written. Do not add them back.

## When a crash comes in

Read the issue. Match the stack to the current code. Fix the cause and add a test that fails if that cause comes back. The 0.1.2 TestFlight build crashes at launch when the download banner is on screen, because the banner was outside the shell environment (`RootView`, `DownloadProgressBanner`). A build after that fix does not need a second workaround.

An endpoint that returns an error is a line in the report (`endpoint failed: …`). Read that line before deciding the portal is empty.
