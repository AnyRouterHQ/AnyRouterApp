# Plan 006: Polish the chat header, drawer bar and Chat/Task switch, and add Apps journey evidence

> **Executor instructions**: Follow this plan step by step. Run every
> verification command and confirm the expected result before moving to the
> next step. If anything in the "STOP conditions" section occurs, stop and
> report — do not improvise. When done, update the status row for this plan
> in `plans/README.md` — unless a reviewer dispatched you and told you they
> maintain the index.
>
> **Drift check (run first)**: `git diff --stat 47c564b..HEAD -- Features/Chat/ChatScreen.swift Features/Threads/ThreadSidebar.swift Features/Chat/ChatModePicker.swift Features/ModelPicker/ModelTitle.swift UITests/Journeys .github/workflows/verify-ui.yml`
> If any in-scope file changed since this plan was written, compare the
> "Current state" excerpts against the live code before proceeding; on a
> mismatch, treat it as a STOP condition.

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW
- **Depends on**: none
- **Category**: bug (UX polish)
- **Planned at**: commit `47c564b`, 2026-12-03

## Why this matters

Screenshots show four chrome problems. (1) The chat header's New chat button is a bare "+", the same glyph as the composer's attachment "+", so one symbol means two things. (2) At accessibility Dynamic Type sizes the drawer's bottom bar (Settings circle plus a "New chat" capsule that is `.fixedSize()`) is wider than the drawer, so controls run off the edge. (3) The Chat / Task switch above the composer says nothing about what Task does. (4) Evidence: there is no journey for the Apps screen, and Settings root has no large-text screenshot. Fixing these makes the app read as stock iOS 26 and gives the audit something to check.

## Current state

Files:
- `Features/Chat/ChatScreen.swift` — chat top bar (toolbar items).
- `Features/Threads/ThreadSidebar.swift` — drawer / sidebar, including `bottomBar`.
- `Features/Chat/ChatModePicker.swift` — the Chat / Task segmented switch, shown from `Features/Chat/Composer.swift:145-149` on an empty chat.
- `Features/ModelPicker/ModelTitle.swift` — the header's title and model name.
- `UITests/Journeys/*.swift` — journeys; the `AnyRouterJourneys` target compiles ONLY this folder.
- `.github/workflows/verify-ui.yml` — journey id to class `case` list.

(a) New chat button, `Features/Chat/ChatScreen.swift:52-64`:
```swift
// Outside the shared glass, with a 44 pt hit target. A bare plus was on screen and not tappable: its
// accessibility frame reached the download capsule, so the hit center was covered (verify-ui 46599393298).
if showsNewChat {
    ToolbarItem(placement: .topBarTrailing) {
        Button { shell.newChat(closeSidebar: false) } label: { Image(systemName: "plus") }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .foregroundStyle(.primary)
            .accessibilityLabel("New chat")
            .accessibilityIdentifier("chat.new")
    }
    .sharedBackgroundVisibility(.hidden)
}
```
The frame fixes a real hit-test bug (verify-ui run 46599393298), so it STAYS. Only the glyph changes.

Drawer New chat, `Features/Threads/ThreadSidebar.swift:129-160` (read lines 129-160 live; abridged):
```swift
private var bottomBar: some View {
    GlassEffectContainer(spacing: 8) {
        HStack {
            Button { shell.presentSettings(closeSidebar: isDrawer) } label: {
                Image(systemName: "gearshape").font(.body.weight(.medium))
                    .frame(width: controlSize, height: controlSize)
                    .glassEffect(.regular.interactive(), in: .circle).contentShape(.circle)
            }
            .accessibilityLabel("Settings").accessibilityIdentifier("sidebar.settings")
            Spacer()
            Button { shell.newChat(closeSidebar: isDrawer) } label: {
                Label("New chat", systemImage: "plus")
                    .font(.body.weight(.medium))
                    // Never cut: at large text the capsule grows instead (the audit flagged "New chat" clipped).
                    .fixedSize()
                    .padding(.horizontal, 16)
                    .frame(minHeight: controlSize)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .contentShape(.capsule)
            }
            .accessibilityIdentifier("sidebar.compose")
        }
        ...
```
`ThreadSidebar` already has `@Environment(\.dynamicTypeSize) private var typeSize` (line 12) and `@ScaledMetric ... controlSize` (line 15). The existing "never cut" comment documents why `.fixedSize()` exists; at accessibility sizes the capsule plus gear is wider than the drawer, so the fix is an icon-only button there, not removing `.fixedSize()`.

(c) `Features/Chat/ChatModePicker.swift` (whole file, 19 lines): a `Picker("Mode", selection: $isTask)` with `Text("Chat").tag(false)` / `Text("Task").tag(true)`, `.pickerStyle(.segmented)`, `.controlSize(.large)`, `.fixedSize()`, `.frame(maxWidth: .infinity)`, id `composer.mode`. Its doc comment: "Task is agent mode: the chat's tools are on, so the model can search, read pages and work in steps until the task is done." PLAN.md D23 (line 41) records the switch and that Task is the chat's Tools switch. `Features/Chat/ChatHeaderLogic.swift` + `Tests/Features/ChatHeaderLogicTests.swift` are the exemplar for a tiny pure logic enum with a Swift Testing test.

(d) Header subtitle: `Features/ModelPicker/ModelTitle.swift:75-80` (`nameText`) is ALREADY `.font(.caption)` with `.foregroundStyle(.primary)`, and its comment says secondary failed the audit (verify-ui 46175057758). The audit note that said "use .secondary on .subheadline" is wrong; doing that would reintroduce the failure. No code change for (d); see Step 5.

(e) Journeys that already exist: `SettingsJourney` (root step "settings-root" but only light + dark passes, `runPasses([.light, .dark])`), `HubJourney` and `ModelPickerJourney` (all three passes: light, dark, large-text, via default `runPasses`), `DrawerJourney` (all three passes). Missing: an Apps journey, and Settings root at large text. Apps is opened from the drawer row `sidebar-apps`; the Apps sheet shows nav bar "Apps" and tile id `apps-tile-email-triage` (see `UITests/ScreenshotTests.swift:837-842`). The verify-ui case list is at `.github/workflows/verify-ui.yml:112-125`; the workflow input description is at line 12.

Conventions:
- AGENTS.md "Design rule: native first": system fonts and semantic colors, 44 pt targets, custom view needs a one-line why comment, `.glassEffect` only on custom floating controls (the drawer bar already uses it).
- Logic goes in pure `*Logic.swift` enums with Swift Testing tests (100% line coverage gate on logic files, `scripts/coverage-gate.sh`).
- Journey structure: copy `UITests/Journeys/DrawerJourney.swift` (36 lines). Helpers in `UITests/Journeys/JourneySupport.swift`: `runPasses`, `openSidebar`, `reveal`, `step`, `audit`, `fail`.
- Existing tests that must keep passing: `UITests/ChromeTests.swift:55` asserts top-bar button labels equal `["Menu", "Model", "More", "New chat"]`; `SidebarTests` and `DrawerJourney` find `sidebar.compose` by id and by label `New chat`; `chat.new` is used in `ChromeTests`. So labels and ids must not change.

## Commands you will need

| Purpose | Command | Expected on success |
|---|---|---|
| Native ratchet | `scripts/native-ratchet.sh` | exit 0 (count not above `scripts/native-baseline.txt`) |
| Source check | `scripts/source-check.sh` | exit 0 (unique Swift file names, no banned type names or Color(red:/Color(hex/.foregroundColor() |
| Secrets | `gitleaks git .` (if installed) | no leaks |
| CI result | `gh run list --workflow CI --branch main -L 1` then `gh run view <id> --log-failed` | latest run for your commit is success |
| UI evidence | `gh workflow run verify-ui.yml --ref main -f journeys=<ids> -f flows=<classes>` then `gh run watch` | run passes; evidence artifact has screenshots (see `.claude/skills/verify-anyrouter-ios/SKILL.md`) |

No local Xcode: do NOT run `xcodebuild`, `swift build`, `node`, `npm`, `bun` or docker (AGENTS.md "Hard rules"). CI is the gate. Say plainly in your report that local builds and tests were skipped.

## Suggested executor toolkit

- Read `.claude/skills/verify-anyrouter-ios/SKILL.md` before Step 6 (how to run journeys and read evidence).
- `ios-design` skill, if available, for the caption styling check in Step 3.

## Scope

**In scope** (only these files):
- `Features/Chat/ChatScreen.swift`
- `Features/Threads/ThreadSidebar.swift`
- `Features/Chat/ChatModePicker.swift`
- `Features/Chat/ChatModeLogic.swift` (create)
- `Tests/Features/ChatModeLogicTests.swift` (create)
- `UITests/Journeys/AppsJourney.swift` (create)
- `UITests/Journeys/SettingsJourney.swift` (add one test method)
- `.github/workflows/verify-ui.yml` (case list and input description)
- `.claude/skills/verify-anyrouter-ios/SKILL.md` (journey id list, line ~21) and `.claude/skills/verify-anyrouter-ios/features/decisions.md` (mention the apps journey, only if that file describes how to reach Apps)
- `PLAN.md` (current-state text, line 160 and D23 line 41 only; delete any Open work line this plan completes)
- `scripts/native-baseline.txt` only if the ratchet says the count went DOWN

**Out of scope** (do NOT touch):
- `Features/ModelPicker/ModelTitle.swift` — the subtitle is already `.primary` on purpose (contrast audit); do not switch it to `.secondary`.
- `Features/Chat/Composer.swift` — the "+" attachment menu keeps its glyph; only the placement of the picker is read, not changed.
- Accessibility labels and ids `chat.new`, `sidebar.compose`, `composer.mode`, labels "New chat", "Menu", "More", "Model".
- `project.yml` (new files are picked up by globs).
- Removing the 44x44 frame on the header button (see STOP conditions).

## Git workflow

Trunk-based (AGENTS.md "Workflow"): work on `main` in your own worktree/clone; no PR, no force-push.
```
git pull --rebase origin main
# one commit per Step 1-4, 6 below
git pull --rebase origin main && git push origin HEAD:main
```
Commit style `type(scope): subject`, simple English, scopes `ui`, `ci`, `docs`. Examples: `fix(ui): use the compose symbol for New chat in the chat header`. End every message with:
`Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
Never name the reference app or its publisher in any file or message (gitleaks bans it). Push after each commit; after each push check CI (red main is your first job).

## Steps

### Step 1: New chat uses the compose symbol (header and drawer)

In `Features/Chat/ChatScreen.swift` line 56 change `Image(systemName: "plus")` to `Image(systemName: "square.and.pencil")`. Keep the 44x44 frame, `contentShape`, label and id. Update the comment above it only to add: the plus is taken by the composer's attach menu, so New chat uses the system compose symbol.

In `Features/Threads/ThreadSidebar.swift` line 144 change `Label("New chat", systemImage: "plus")` to `Label("New chat", systemImage: "square.and.pencil")`.

**Verify**:
- `grep -n 'systemName: "plus"' Features/Chat/ChatScreen.swift` → no output.
- `grep -n 'square.and.pencil' Features/Chat/ChatScreen.swift Features/Threads/ThreadSidebar.swift` → 2 matches.
- `scripts/native-ratchet.sh` → exit 0.
- Commit `fix(ui): use the compose symbol for New chat`, push, CI green.

### Step 2: Drawer bottom bar at accessibility text sizes

In `ThreadSidebar.swift`, move the New chat button's label into a private computed property `newChatLabel` that branches on `typeSize.isAccessibilitySize`:
```swift
@ViewBuilder private var newChatLabel: some View {
    if typeSize.isAccessibilitySize {
        // Icon only at accessibility sizes: the gear plus a text capsule is wider than the drawer there.
        // The Label keeps "New chat" as the accessibility label.
        Label("New chat", systemImage: "square.and.pencil")
            .labelStyle(.iconOnly)
            .font(.body.weight(.medium))
            .frame(width: controlSize, height: controlSize)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(.circle)
    } else {
        Label("New chat", systemImage: "square.and.pencil")
            .font(.body.weight(.medium))
            // Never cut: at large text the capsule grows instead (the audit flagged "New chat" clipped).
            .fixedSize()
            .padding(.horizontal, 16)
            .frame(minHeight: controlSize)
            .glassEffect(.regular.interactive(), in: .capsule)
            .contentShape(.capsule)
    }
}
```
and use `Button { shell.newChat(closeSidebar: isDrawer) } label: { newChatLabel }` keeping `.accessibilityIdentifier("sidebar.compose")`. `controlSize` is a `@ScaledMetric`, so the circle is at least 44 pt (confirm `ARTheme.controlSize` >= 44 with `grep -n "controlSize" Core/**/ARTheme.swift Features/**/ARTheme.swift`; if it is below 44 add `.frame(minWidth: 44, minHeight: 44)` to the icon-only case). Do not touch the gear button or the `GlassEffectContainer`.

**Verify**:
- `scripts/native-ratchet.sh` → exit 0; `scripts/source-check.sh` → exit 0.
- Commit `fix(ui): icon-only New chat in the drawer at accessibility text sizes`, push, CI green.
- Visual proof is in Step 6 (drawer large-text screenshot).

### Step 3: One-line caption under the Chat / Task switch

Create `Features/Chat/ChatModeLogic.swift` (name verified unique; `grep -rn ChatModeLogic --include=*.swift .` found nothing at planning time):
```swift
import Foundation

/// The line under the empty chat's Chat / Task switch: what the selected mode does.
enum ChatModeLogic {
    static func caption(isTask: Bool) -> String {
        isTask ? "Can search, read pages and work in steps" : "Answers in one reply"
    }
}
```
Use plain `String` returns so no `??` fallbacks are added (coverage gate counts them).

Edit `Features/Chat/ChatModePicker.swift`: wrap the Picker in `VStack(spacing: 6)` and add under it
```swift
Text(ChatModeLogic.caption(isTask: isTask))
    .font(.footnote)
    .foregroundStyle(.secondary)
    .multilineTextAlignment(.center)
    .accessibilityIdentifier("composer.mode.caption")
```
Move `.frame(maxWidth: .infinity)` to the VStack (keep `.fixedSize()` on the Picker only) and keep the id `composer.mode` on the Picker. Update the struct doc comment with one clause: the caption says what the selected mode does. Do not put the caption in an `accessibilityHint` as well (it would be read twice).

**Verify**:
- `scripts/source-check.sh` → exit 0 (unique file name).
- Test (see Test plan) added in the same commit.
- Commit `feat(ui): say what Chat and Task do under the switch`, push, CI green (build, unit tests, coverage gate).

### Step 4: Settings root at large text (journey)

In `UITests/Journeys/SettingsJourney.swift` add, next to `testSignedOutAccountRowsStayApart`:
```swift
/// Settings root in large text: the rows and the section titles wrap instead of clipping.
func testRootAtLargeText() {
    runPasses([.largeText]) { app, _ in
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        openSettings(app)
        step("settings-root-large")
        audit(app, "settings-root-large")
    }
}
```
Hub and model picker already run light, dark and large-text, so add nothing for them.

**Verify**: `scripts/source-check.sh` → exit 0. Commit `test(ui): Settings root at large text`.

### Step 5: Header subtitle contrast — evidence only

No code change. After Step 6's run, open the model-picker and composer journey audit output (`audit.tsv` in the evidence) and look for a contrast finding on the "Model" element in the chat header. If none: done, mention it in the report. If one exists: STOP and report the exact finding; do not change `ModelTitle.swift` (see STOP conditions).

### Step 6: Apps journey and workflow wiring

Create `UITests/Journeys/AppsJourney.swift`, modelled on `DrawerJourney.swift`:
```swift
import XCTest

/// Apps: open the list from the sidebar row and read it in light, dark and large text.
@MainActor
final class AppsJourney: JourneyCase {
    func testOpenAppsFromTheSidebar() {
        runPasses { app, _ in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            openSidebar(app)
            let row = app.buttons["sidebar-apps"]
            reveal(row, in: app)
            row.tap()
            XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10), "Apps opens")
            XCTAssertTrue(app.buttons["apps-tile-email-triage"].waitForExistence(timeout: 5), "tiles are listed")
            step("apps-list")
            audit(app, "apps")
        }
    }
}
```
(The journeys target compiles only `UITests/Journeys`, so use only helpers from `JourneySupport.swift`; do not import anything from `UITests/`.)

Edit `.github/workflows/verify-ui.yml`: add `apps) c=AppsJourney ;;` after the `response-details) c=ResponseDetailsJourney ;;` line, and add `apps` to the description list on line 12. Edit `.claude/skills/verify-anyrouter-ios/SKILL.md` line ~21 to list `apps` too.

**Verify**:
- `grep -n "AppsJourney" .github/workflows/verify-ui.yml` → 1 match.
- `scripts/source-check.sh` → exit 0.
- Commit `ci(ui): add an Apps journey`, push, wait for CI green.
- Then `gh workflow run verify-ui.yml --ref main -f journeys=apps,drawer,settings,composer -f flows=ChromeTests,SidebarTests`; `gh run watch` → run succeeds. Download evidence per SKILL.md, read: `drawer/large-text-*` (gear and the icon-only New chat both on screen, nothing off the left edge), `composer/*` (caption under Chat/Task, readable, no audit finding on it), `settings/large-text-*-settings-root-large.png`, `apps/*-apps-list.png` for all three passes.

## Test plan

- New `Tests/Features/ChatModeLogicTests.swift`, structured like `Tests/Features/ChatHeaderLogicTests.swift` (Swift Testing, `@testable import AnyRouter`, one `struct`, `@Test` functions):
  - `caption(isTask: false)` equals "Answers in one reply".
  - `caption(isTask: true)` equals "Can search, read pages and work in steps".
  - The two captions differ (the test that fails if someone makes the caption static, which is the intent: the user sees what the selection will do).
- UI: `AppsJourney` (new), `SettingsJourney.testRootAtLargeText` (new). Existing `ChromeTests` and `SidebarTests` must still pass because ids and labels are unchanged.
- Verification: CI green on the final commit (`gh run list --workflow CI --branch main -L 1`), plus the verify-ui run in Step 6.

## Done criteria

- [ ] `grep -n 'systemName: "plus"' Features/Chat/ChatScreen.swift Features/Threads/ThreadSidebar.swift` returns no matches
- [ ] `grep -rn "chat.new\|sidebar.compose" Features | wc -l` is unchanged from before (ids kept)
- [ ] `Features/Chat/ChatModeLogic.swift`, `Tests/Features/ChatModeLogicTests.swift`, `UITests/Journeys/AppsJourney.swift` exist
- [ ] `scripts/native-ratchet.sh` and `scripts/source-check.sh` exit 0
- [ ] CI on the last commit is green (including coverage gate)
- [ ] verify-ui run for `apps,drawer,settings,composer` succeeded and the large-text drawer shows no off-screen control
- [ ] `PLAN.md` line 160 now says the top right holds More then a compose button (square.and.pencil) for a new chat, and D23 (line 41) mentions the caption; no other lines changed
- [ ] No files outside the in-scope list modified (`git status`)
- [ ] `plans/README.md` status row updated (if it exists)

## STOP conditions

Stop and report (do not improvise) if:
- The excerpts in "Current state" do not match the live code (drift).
- You find you must remove the 44x44 `.frame` on the header New chat button to make something work. It exists for a real hit-test bug (verify-ui 46599393298); removing it needs evidence from a verify-ui run showing `chat.new` still hittable with a download banner on screen (`ChromeTests.testStartScreenHidesNewChatButKeepsMore`).
- `ChromeTests` or `SidebarTests` fail after Step 1 or 2 (a label or id changed by mistake).
- The caption fails the accessibility audit (contrast or clipped text) in the composer journey. Report the finding instead of switching to `.primary` or a custom color.
- The header subtitle audit flags contrast (Step 5): do not change `ModelTitle.swift`; report.
- `scripts/native-ratchet.sh` fails, or any step needs a file outside the scope list.
- A step's verification fails twice after a reasonable fix attempt.

## Maintenance notes

- If another `+` is added anywhere in the chrome, keep "plus" for add/attach and `square.and.pencil` for New chat.
- The Chat / Task caption strings live in one place (`ChatModeLogic`); if Task gains behavior (D23, D24 in PLAN.md), update the text and its test together.
- A reviewer should check: ids and labels unchanged, the icon-only drawer button keeps the "New chat" accessibility label, and the caption sits under the switch without crowding the suggestions (TestFlight feedback #76 asked for system padding above the switch).
- Deferred: iPad regular-width layouts of the drawer bar (not affected by large text in the same way); run `-f ipad=true` once if you want that evidence.
- Audit-note corrections: (d) the model subtitle is already `.primary` by design; Hub, model picker and drawer journeys already cover large text; only Apps and Settings root large-text were missing.
