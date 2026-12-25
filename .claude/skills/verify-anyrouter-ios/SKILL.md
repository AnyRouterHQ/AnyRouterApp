---
name: verify-anyrouter-ios
description: Verify the AnyRouter iPhone and iPad app (SwiftUI) the way a user uses it, by running XCUITest journeys and UI flows on a GitHub Actions iOS Simulator and reading the screenshots. Use to prove a UI, UX, toggle, interaction or layout change, or to learn what a screen does. This repo has no local Xcode or Simulator.
---

# Verify AnyRouter on iOS

The app is native SwiftUI. Nothing builds or runs on this host, so the "running app" is a GitHub Actions macOS runner. Two kinds of test run on demo data (`-ARDemoData YES`: fake engines, fake account, no network):

- **Journeys** (`UITests/Journeys/`, ids below): tap through a user path, attach a screenshot at every step, run the accessibility audit, in light, dark and large-text passes.
- **Flows** (`UITests/*Tests.swift`): functional tests with assertions. They give pass or fail per test. Most attach no screenshots.

On iPhone the root is a tab bar: Chats, Apps, Models, Settings. A chat pushes over the Chats tab (Back is the nav button `Chats`). iPad keeps a split view with a sidebar.

Read `features/README.md`, then the feature file for what you verify. Each file names the journey or flow class that drives it.

## Launch

```bash
S=.claude/skills/verify-anyrouter-ios/scripts
RUN=$($S/run.sh <journey ids | all | none> [flows: classes | all | none] [ipad: true])   # prints the run id, does not wait
```

- Journey ids: `theme`, `drawer`, `composer`, `model-picker`, `settings`, `hub`, `response-details`, `apps`, `tasks`, `account`. Flows are test classes, for example `-f flows=ArtifactsFlowTests,DecisionsTests`. Pass `none` for the one you do not want.
- The run builds once (about 8 minutes cold, less cached), then runs on an iPhone 17 Pro class simulator. `ipad=true` adds iPad Pro 13-inch and iPad mini with `PadLayoutTests`. The nightly run (00:17 UTC) does everything on iPhone, and `PadLayoutTests`, `SidebarTests` and `SearchTests` on both iPads.
- It only runs code that is pushed to main. A local edit is not verified until CI has run it. A build error anywhere in `UITests/` (flows included) fails every run, so read the build step first.
- Runner budget (AGENTS.md): main only, one run at a time, only when `doctor.sh` shows nothing else in flight. A newer waiting run replaces an older waiting one, so a careless dispatch can cancel someone else's.
- Sub-agents: record `$RUN` and the `fetch.sh` line in your report and stop. Do not poll. The main session watches: `gh run watch "$RUN" --interval 120 --exit-status` as a background job, never in a loop.
- Ready means the run is completed and the `verify-evidence` artifact exists. A green run with no artifact is a failure.

## Doctor

Read-only. Run before launching and whenever a run looks wrong.

```bash
$S/doctor.sh
```

It prints: the workflow is on the default branch; other macOS runs in flight; the last main CI; the last three Verify UI runs with the step that failed; the evidence artifacts still downloadable (retention 14 days).

- A failed `Build for testing` step is a compile error in a UI test or the app. Read it with `gh run view <id> --log-failed | grep "error:"`. Fix it before dispatching again.
- Main CI red does not stop a verify run, but a journey failure may then be a build failure. Read the failing step first.

## Drive

The harness is `JourneyCase` (`UITests/Journeys/JourneySupport.swift`) for journeys and `XCUIApplication.launchedOnDemoData()` plus `UITests/Flows/UITestIDs.swift` for flows. To prove a new path, add a journey or flow, push, run it.

- `runPasses { app, pass in ... }` launches once per pass (light, dark, large text). `step("name")` saves a screenshot. Call it after each action and after the result. `audit(app, "screen")` records accessibility findings. They are evidence, not failures.
- Moves: `openSidebar` (iPhone: back to the Chats list; iPad: the column), `openSettings` (the Settings tab), `reveal(_:in:)` (scroll to it), `composer(_:)`, `greeting(_:)`, `brightness()`. A flow uses `app.revealSidebar(whenVisible:)`, `app.appsEntry`, `app.settingsEntry` (UITests/SidebarSupport.swift, not visible to journeys: inline the lookup there).
- Prefer ids and labels. Stable labels: `Model` (value is the selected model), `Add` (the + menu), `Send`, `Stop`, `Voice input`, `Settings`, `New chat`, `Chats` (back). Grep `accessibilityIdentifier` in `Features/` for ids. When one is missing, add it in the app in the same commit as the test.
- Demo launch arguments (full list in the header of `App/DemoData.swift`): `-ARDemoData YES` (required), `-ARDemoSignedOut YES`, `-ARDemoOnboarding YES`, `-ARAppearance light|dark`, `-ARDemoKeepSettings YES` (keep settings across a relaunch), `-ARDemoParts YES`, `-ARDemoTools YES`, `-ARDemoSources YES`, `-ARDemoMemories YES`, `-ARDemoArtifactChat YES`, `-ARDemoAttachFile YES`, `-ARDemoFail rateLimited` with `-ARDemoStore fresh|keep`, `-ARDemoStream 1000@20`, `-ARDemoApproval YES`, `-ARDemoDecisionPhoto YES`.
- The iPhone Chats list stays in the accessibility tree while a chat is open, so `exists` is not "visible". Use `isOnScreen` or `waitHittable`.
- `openSidebar` and `openSettings` pop the open chat on iPhone, because the tab bar is hidden inside a chat. A journey that must come back to the same chat reopens it from the Chats list, then waits for its reply text before it asserts anything.
- New journey: extend `JourneyCase`, add a `case` and the id to the description in `.github/workflows/verify-ui.yml`, add a feature file. File and type names must be unique in the repo (`scripts/source-check.sh`).

## Evidence

```bash
$S/fetch.sh "$RUN"      # refuses a run that has not finished
```

Evidence goes to `${VERIFY_OUT:-$HOME/.cache/anyrouter-verify}/<run-id>/`. Nothing in this skill deletes it. Layout:

- `<device>/<journey>/<pass>-<NN>-<step>.png`, where `<journey>` is the class name without `Journey`, lowercased (`modelpicker`). Also `<device>/audit.tsv`, `audited.tsv`, `results.tsv`.
- `results-<device>.txt`: pass or fail per test (journeys and flows). `summary-<device>.json`: xcresult summary, empty when a leg was cut off. `journeys.md`: the workflow's report. `report.md`: the same, rebuilt locally.
- Flows that save screenshots: `ArtifactsFlowTests` (`<device>/artifacts/`), `PaperTests` (`paper/`). Every other flow gives only the result line, so say "asserted, not looked at" for those.

Read `results-<device>.txt` and `journeys.md` first, then open the PNGs of each failing step and the step before it.

Proof standards:

- Drive the real path: taps, typing, swipes, relaunch. No internal setters, no test-only buttons.
- Capture the action and the result, not only the final screen.
- A toggle is proven by its effect after a relaunch (`-ARDemoKeepSettings YES`), not by the switch flipping.
- A passing test with unread screenshots is half a proof. Look for clipped text, overlap, wrong colors, an unexpected keyboard, an empty screen.
- Demo data fakes the network. AnyRouter cloud calls, Clerk sign-in, account deletion on the server, reports, real downloads and model output are not exercised. Say so when a change touches them.
- A journey whose precondition the demo data lacks reports a failure. Do not weaken it. Write the reason in that feature's Gotchas.
- Name the passes (light, dark, large text) and the device you looked at.

## Cleanup

Nothing runs on this host, so there is nothing to stop.

- Cancel only a run you started and no longer need: `gh run cancel <id>`.
- Delete only evidence folders you made and do not cite. Never delete the folder of a run named in a report.
- The CI artifact expires after 14 days by itself.

## Helpers

All in `scripts/`, all executable. `$S` is `.claude/skills/verify-anyrouter-ios/scripts`.

- `doctor.sh`: the read-only check above.
- `run.sh <journeys> [flows] [ipad]`: dispatch on main, print the run id.
- `fetch.sh <run-id>`: download the evidence, write `report.md`, print the path.
- `journeys-report.py <evidence-dir>`: builds the journeys table. The workflow runs it too.
- `scripts/ux-score.py` (repo root): scores screenshots and audits against `docs/ux-rubric.md`. `ux-score.yml` runs it after every Screenshots and Verify UI run on main. `audited.tsv` is what lets it tell a clean audit from no audit, so keep `audit()` calling it.

## Keeping it honest

Run `/pstack:maintain-verification-skill` when features change. `features/README.md` lists which features have a journey, a flow, or neither.
