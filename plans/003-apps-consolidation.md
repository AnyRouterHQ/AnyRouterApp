# Plan 003: Give Apps one data-driven list and keep only the useful mini apps

> **Executor instructions**: Follow this plan step by step. Run every
> verification command and confirm the expected result before moving to the
> next step. If anything in the "STOP conditions" section occurs, stop and
> report; do not improvise. When done, update the status row for this plan
> in `plans/README.md`, unless a reviewer dispatched you and told you they
> maintain the index.
>
> **Drift check (run first)**: `git diff --stat 47c564b..HEAD -- Features/Decisions Features/Paste Features/Clipboard Features/Presets Features/Chat/Composer.swift Features/Shell catalog/decision-apps.json Core/Records.swift Tests/Features UITests PLAN.md`
> If any in-scope file changed since this plan was written, compare the
> "Current state" excerpts against the live code before proceeding; on a
> mismatch, treat it as a STOP condition.

## Status

- **Priority**: P2
- **Effort**: L
- **Risk**: MED
- **Depends on**: none. Plan 002 (Scan Text) adds its own row to the registry built here. If `plans/002-*.md` is already DONE when you start, add its `scanText` entry in step 2 (see there); otherwise do not invent it.
- **Category**: tech-debt
- **Planned at**: commit `47c564b`, 2026-12-03

## Why this matters

The Apps list is two hand-built lists glued together: decision tiles from `DecisionAppsLogic.tiles`, then a separate "Extract" button section, each with a hand-drawn HStack, a manual chevron and `.foregroundStyle(.red)` for errors. Adding any new app means editing the view. Three of the seven bundled decision apps are weak (incident-triage, policy-check are already covered by the custom decision's samples; "paste" is a decision app only so a `PasteCard` can show). After this plan Apps is one registry-driven, native list in sections; the two weak apps are gone; on-device paste detection (JSON, JWT, cron, stack trace, color) lives with the clipboard/composer flow instead of a fake app; a custom decision can be saved as an app; and a signed-out user sees "Sign in to run" instead of a dead model picker.

## Current state

Files and roles:
- `Features/Decisions/AppsScreen.swift` (118 lines): `AppsDestination`, `AppsSheet` (NavigationStack + Recent sheet), `AppsScreen` (the list).
- `Features/Decisions/DecisionAppsLogic.swift`: `DecisionApp` model, `AppTile`, `DecisionAppsLogic` (`tiles`, `load`, `problem(with:)`, request/result text).
- `Features/Decisions/DecisionRunnerScreen.swift`: one runner for every app and the custom decision.
- `Features/Decisions/DecisionsStore.swift`: `apps`, `appsError`, `start(_:)`, `restore(_:)`, `selectedModel`, `blocker`.
- `Features/Decisions/DecisionRunRecord.swift`: the SwiftData `@Model` pattern to copy (JSON in `Data`).
- `Features/Paste/PasteLogic.swift` (`detect`, `rows`, `title`) and `Features/Paste/PasteCard.swift`.
- `Features/Clipboard/ClipboardLauncher.swift`, `Features/Presets/ComposerSuggestionLogic.swift`, `Features/Presets/PasteOfferLogic.swift`, `Features/Chat/Composer.swift`: the clipboard/paste flow.
- `Design/ErrorLabel.swift`: the repo's existing error line component.
- `catalog/decision-apps.json`: 7 apps (email-triage, receipt-sort, traffic-sign, incident-triage, policy-check, tone-check, paste).

Excerpts (copied from live code):

`Features/Decisions/AppsScreen.swift:5`
```swift
enum AppsDestination: Hashable { case runner, extract }
```
`Features/Decisions/AppsScreen.swift:64-86` (error colored by hand, hand-made row, manual chevron)
```swift
if let error = store.appsError {
    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
}
ForEach(DecisionAppsLogic.tiles(for: store.apps)) { tile in
    Button { open(tile) } label: {
        HStack {
            Label { VStack(alignment: .leading) { Text(tile.title).font(.headline); Text(tile.subtitle).font(.subheadline).foregroundStyle(.secondary) } } icon: { Image(systemName: tile.symbol) }
            Spacer()
            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.tertiary)
        }
        ...
    .accessibilityIdentifier("apps-tile-\(tile.id)")
```
`Features/Decisions/AppsScreen.swift:88-107`: a second `Section` with the same hand-built row for Extract, id `apps-extract`.

`Features/Decisions/DecisionAppsLogic.swift:64-72`
```swift
enum DecisionAppsLogic {
    /// The app whose screen also shows what the device itself found in the paste (`PasteLogic`).
    static let pasteAppID = "paste"
    static func tiles(for apps: [DecisionApp]) -> [AppTile] {
        apps.map { AppTile(id: $0.id, ..., target: .decision($0.id)) }
            + [AppTile(id: "custom", title: "Custom decision", subtitle: "Write your own questions", symbol: "slider.horizontal.3", target: .custom)]
    }
```
`DecisionAppsLogic.problem(with:)` (line 90) validates an app: questions non-empty, unique ids, choice needs 2+ distinct options, score 2 to 10 levels, result line tokens are question ids.

`Features/Decisions/DecisionRunnerScreen.swift:29`
```swift
if store.app?.id == DecisionAppsLogic.pasteAppID { PasteCard(state: store.state) }
```
`PasteCard` is referenced only there (verified with grep: `PasteCard` appears in `Features/Paste/PasteCard.swift` and that one line, plus UI id `paste-card` in `UITests/PasteAppTests.swift`).

`Features/Shell/ShellModel.swift:107-135`: `open(.apps|.extract, ...)`, `decide(about:)` sets `decisionDraft` and opens Apps; `Features/Shell/AppShell.swift:22-23` presents `AppsSheet` and `ExtractSheet` as separate sheets. Extract is therefore also reachable from the composer "Extract fields" button (`Features/Chat/Composer.swift:423`, id `composer.extract`). Keep both entry points.

`Features/Decisions/DecisionsStore.swift:192-197` `restore(_:)` finds the app with `apps.first { $0.id == record.appID }`; saved apps (step 6) must be found there too.

`Features/Decisions/DecisionRunRecord.swift` (the model pattern): `@Model final class`, `@Attribute(.unique) var id: UUID`, JSON stored as `Data`, decoded with `try?`. Registered in `Core/Records.swift:222-223`:
```swift
for: ThreadRecord.self, MessageRecord.self, DecisionRunRecord.self, MemoryRecord.self, AgentRunRecord.self, SkillRecord.self,
ArtifactRecord.self, configurations: configuration
```

`Design/ErrorLabel.swift` exists: `ErrorLabel("text")` (red symbol, primary text, already used in `Features/Hub/HubScreen.swift:97`). Use it instead of `Label(...).foregroundStyle(.red)`.

Presets: `Features/Presets/presets.json:305-312` has `"id": "decide"`, `"skill": "decision-helper"`, title "Weigh a decision", prompt "Help me decide between two options. Ask me what they are and what matters most, then make a pros and cons table...". `Features/Skills/BundledSkills.swift:117` defines the `decision-helper` skill. This is a conversational chat preset (pros and cons table, any chat model, works signed out). The Decisions apps call the cloud `POST /api/v1/decisions` for calibrated probabilities. They are not duplicates. **Leave the preset in place** (see Scope).

Conventions that apply (AGENTS.md):
- Native first: `List`/`Section`, `Label`, `NavigationLink(value:)`, no manual chevron, semantic colors, 44 pt hit areas. A custom view needs a one-line comment saying why. `scripts/native-ratchet.sh` fails if a file gains custom-UI patterns.
- Coverage gate: logic in pure `*Logic.swift` files with 100% line coverage; each `?? fallback` counts as a line. Views stay thin.
- File names must be unique across the repo; no type named `Attachment`, `Test`, `Tag`, `Issue`.
- Never name the reference app or its publisher in any file.

## Commands you will need

No local Xcode. CI is the gate (AGENTS.md "Workflow"): commit to `main`, push, read the run.

| Purpose | Command | Expected on success |
|---|---|---|
| Native-UI ratchet | `scripts/native-ratchet.sh` | exit 0, no `::error` |
| Update baseline after converting files | `scripts/native-ratchet.sh --update` | prints new, lower or equal hit total |
| Source check (unique Swift names, banned patterns) | `scripts/source-check.sh` | exit 0 |
| Secret scan | `gitleaks git .` (if installed) | no leaks |
| Find stragglers | `grep -rn "<pattern>" Features Tests UITests catalog PLAN.md` | as stated per step |
| Push and read CI | `git pull --rebase origin main && git push origin HEAD:main`, then `gh run list --workflow CI --branch main -L 1` | latest run `completed success` |
| CI failure log | `gh run view <id> --log-failed` | n/a |
| UI evidence | `gh workflow run verify-ui.yml --ref main -f journeys=<ids> -f flows=<classes>` (see `.claude/skills/verify-anyrouter-ios/SKILL.md`) | run green, screenshots read |

Do NOT run `xcodebuild`, `swift build`, `node`, `bun` or docker. Say plainly in your final report that local builds and tests were skipped.

## Suggested executor toolkit

- Read `.claude/skills/verify-anyrouter-ios/SKILL.md` before step 9.
- Exemplars to copy: `Tests/Features/DecisionAppsLogicTests.swift` (Swift Testing structure, catalog loading), `Tests/Features/DecisionsStoreTests.swift` (in-memory SwiftData context, store tests), `Tests/Features/PasteLogicTests.swift`, `Tests/Features/PasteOfferTests.swift`.

## Scope

**In scope**:
- `Features/Apps/AppEntry.swift` (create), `Features/Apps/AppsLogic.swift` (create), `Features/Apps/AppsScreen.swift` (moved from `Features/Decisions/`), `Features/Apps/AppRow.swift` (create), `Features/Apps/SavedDecisionApp.swift` (create)
- `Features/Decisions/DecisionAppsLogic.swift` (remove `AppTile`, `tiles`, `pasteAppID`), `DecisionRunnerScreen.swift`, `DecisionsStore.swift`, `DecisionsLogic.swift` (only if the draft-to-app mapping lives there; prefer `AppsLogic`)
- `Features/Paste/PasteCard.swift`, `Features/Paste/PasteLogic.swift` (read-only unless a signature must change)
- `Features/Presets/ComposerSuggestionLogic.swift`, `Features/Presets/ComposerSuggestionsRow.swift`, `Features/Chat/Composer.swift` (paste detection hook, step 5)
- `Core/Records.swift` (one schema entry)
- `catalog/decision-apps.json`
- Tests: `Tests/Features/AppsLogicTests.swift` (create), `Tests/Features/DecisionAppsLogicTests.swift`, `Tests/Features/DecisionsStoreTests.swift`, `Tests/Features/ComposerSuggestionLogicTests.swift` (or the existing file for that type; find with grep)
- UI tests: `UITests/PasteAppTests.swift` (rewrite or delete), `UITests/DecisionsTests.swift`, `UITests/ExtractTests.swift`, `UITests/PhotoDecisionTests.swift`, `UITests/ScreenshotTests.swift` (ids only)
- `scripts/native-baseline.txt` (via the update command), `PLAN.md`

**Out of scope** (do NOT touch):
- `Features/Presets/presets.json` "decide" preset and `decision-helper` skill: a chat preset, not a duplicate (see Current state). Mention in the report that it was kept and why.
- `DecisionsLogic.samples` ("Policy", "Incident", "Email" custom-decision samples at `Features/Decisions/DecisionsLogic.swift` ~lines 55-80): these are custom-decision starter samples and stay.
- `Features/Extract/*` internals, `ShellModel.open(.extract)`, the composer "Extract fields" entry.
- The `decide` agent tool (`Engines/Tools/DecideTool.swift`) and the `/decisions` service.
- A chat-model fallback for signed-out decisions. Follow-up only.
- `project.yml` (folder globs pick up new files).

## Git workflow

- Trunk-based: commit on `main`, `git pull --rebase origin main`, `git push origin HEAD:main`. No branches or PRs for agent work. Never force-push.
- Commits: `type(scope): subject`, simple English, scopes `app`, `ui`, `core`, `docs`, `ci`. Example from `git log`: `fix(ui): system padding above the Chat / Task switch (fixes #76)`.
- End each commit message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Put `[skip ci]` only on a docs-only commit. Never push code you have not type-checked by reading: red main blocks every lane. Commit per step, but push after steps 4, 7 and 9 only, and read CI each time.

## Steps

### Step 1: Pin the baseline

Run these and record the results in your notes (no edits):
`grep -rn "PasteCard\|pasteAppID\|apps-tile-paste\|paste-card" Features Tests UITests`
`grep -rn "incident-triage\|policy-check\|apps-tile-incident\|apps-tile-policy" Features Tests UITests catalog PLAN.md .github scripts`

**Verify**: the first grep matches only the files named in "Current state" (`PasteCard.swift`, `DecisionRunnerScreen.swift:29`, `DecisionAppsLogic.swift:66`, `UITests/PasteAppTests.swift`). The second matches `catalog/decision-apps.json` and `Tests/Features/DecisionAppsLogicTests.swift:32` only. If `PasteCard` has any other consumer, or the second grep shows ScreenshotTests/journeys using those apps: STOP.

### Step 2: Add the registry and pure list logic

Create `Features/Apps/AppEntry.swift`:
```swift
/// One row of the Apps list. Adding an app is one more case here and one more case in `AppsLogic`.
enum AppEntry: Hashable, Identifiable, Sendable {
    case extract
    case customDecision
    case decision(DecisionApp)        // a bundled app
    case saved(DecisionApp)           // a user's saved custom decision (step 6)
    // plan 002 (only if DONE): case scanText
    var id: String { ... }            // "extract", "custom", "decision-<id>", "saved-<id>"
}
```
(`DecisionApp` is `Equatable, Codable`; add `Hashable` conformance to it in `DecisionAppsLogic.swift` if the compiler needs it. Keep `id` strings stable: they become UI test identifiers.)

Create `Features/Apps/AppsLogic.swift` (pure, no SwiftUI):
```swift
struct AppsSection: Identifiable, Equatable { var id: String; var title: String; var entries: [AppEntry] }
struct AppRowModel: Equatable { var title: String; var subtitle: String; var symbol: String; var needsSignIn: Bool; var identifier: String }
enum AppsLogic {
    static let signInSubtitle = "Sign in to run"
    /// "Read & extract": Extract (and Scan Text when it exists). "Decide": Custom decision, saved apps, then bundled apps.
    static func sections(bundled: [DecisionApp], saved: [DecisionApp]) -> [AppsSection]
    static func row(_ entry: AppEntry, signedIn: Bool) -> AppRowModel
}
```
Rules: section order "Read & extract" then "Decide". Inside "Decide": `.customDecision` first, then `.saved` (newest first as given), then `.decision` in catalog order. Omit a section with no entries. `row`: title and symbol per entry (Extract: "Extract", "doc.text.magnifyingglass", "Fields from a receipt, bill, invoice or email"; Custom decision: "Custom decision", "slider.horizontal.3", "Write your own questions"; decision/saved: the app's title, symbol, `inputHint`). Decision, custom and saved entries get `needsSignIn = !signedIn` and, when true, the subtitle `signInSubtitle`; Extract never needs sign-in (it runs on any chat model). Identifiers: `apps-tile-<app id>` for decision apps (unchanged), `apps-tile-custom`, `apps-extract`, `apps-saved-<id>`. Keeping the old ids keeps the existing UI tests valid.

**Verify**: `scripts/source-check.sh` → exit 0 (names unique). Nothing else builds yet.

### Step 3: Build the native list and move the screen

`git mv Features/Decisions/AppsScreen.swift Features/Apps/AppsScreen.swift`. Rewrite:
- Routes: replace `AppsDestination` with `enum AppsRoute: Hashable { case decision(String), saved(String), custom, extract, inProgress }`. `inProgress` means "the store already holds the form, do not reset it" (used for Recent restore and the composer draft, which today do `path = [.runner]` after `store.startCustom(...)`/`store.restore(...)`).
- `AppsScreen` becomes a `List` of `ForEach(AppsLogic.sections(...))` → `Section(section.title)` → `AppRow`. `AppRow` (`Features/Apps/AppRow.swift`) is `NavigationLink(value: route) { Label { VStack(alignment: .leading) { Text(title).font(.headline); Text(subtitle).font(.subheadline).foregroundStyle(.secondary) } } icon: { Image(systemName: symbol) } }` with `.accessibilityIdentifier(row.identifier)`. No `Spacer`, no chevron image, no `.frame(minHeight:)` hack (a `List` row is already 44 pt), no `Button`. Mark a `needsSignIn` row's subtitle with a `lock` SF Symbol via the subtitle `Label`, not a color.
- Errors: `if let error = store.appsError { Section { ErrorLabel(error) } }`.
- Route to screen in `AppsSheet`'s `.navigationDestination(for: AppsRoute.self)`: `.extract` → `ExtractScreen()`; the others → a small `AppRunnerEntry(route:showsRecent:)` view that, in `.onAppear` guarded by a `@State private var started = false`, calls `store.start(...)` (`.decision(id)`: the bundled app with that id; `.saved(id)`: the saved app; `.custom`: `start(nil)`; `.inProgress`: nothing) and then shows `DecisionRunnerScreen(showsRecent:)`. Compute `started` so the first body render already shows a reset form (call `start` in `init`-time via `.task` is NOT enough: verify no flash of the previous run's state in step 9).
- `AppsSheet`: Recent's `onRestore` and the composer-draft branch set `path = [.inProgress]`. Keep `.task { store.attach(context); store.loadApps(); ... }` as today.
- Keep the toolbar (Close, Recent `apps-recent`).
- Delete `AppTile` and `DecisionAppsLogic.tiles(for:)` and their uses; delete `Tests` for `tiles` (grep `tiles(` in `Tests/`; adjust, do not leave dead tests).

**Verify**: `grep -rn "AppTile\|tiles(for\|AppsDestination" Features Tests UITests` → no matches. `scripts/source-check.sh` → exit 0. `scripts/native-ratchet.sh` → exit 0 (the new files must add zero custom-UI patterns).

### Step 4: Unit tests for the list, then push and read CI

Create `Tests/Features/AppsLogicTests.swift` (see Test plan). Remove the `tiles` assertions from `Tests/Features/DecisionAppsLogicTests.swift`.
Push (`feat(ui): Apps is one native, sectioned list`) and read CI.

**Verify**: `gh run list --workflow CI --branch main -L 1` → `completed success`, coverage gate green. On red: `gh run view <id> --log-failed`, fix as a new commit.

### Step 5: Cut incident-triage and policy-check

Edit `catalog/decision-apps.json`: delete the objects with `"id": "incident-triage"` and `"id": "policy-check"` (they run lines ~195 and ~242 today). Keep email-triage, receipt-sort, traffic-sign, tone-check (and `paste` until step 6). Update `Tests/Features/DecisionAppsLogicTests.swift:31-33`:
```swift
#expect(try apps().map(\.id) == ["email-triage", "receipt-sort", "traffic-sign", "tone-check", "paste"])
#expect(try Set(apps().map(\.id)).count == 5)
```
Check `.github/`, `UITests/ScreenshotTests.swift`, `UITests/Journeys/` and `PLAN.md` for the two ids (step 1 grep). Do not touch `DecisionsLogic.samples`.

**Verify**: `python3 -c "import json;print([a['id'] for a in json.load(open('catalog/decision-apps.json'))['apps']])"` → `['email-triage', 'receipt-sort', 'traffic-sign', 'tone-check', 'paste']`. `grep -rn "incident-triage\|policy-check" Features Tests UITests catalog PLAN.md` → no matches.

### Step 6: Move paste detection to the clipboard/composer flow, remove the "paste" app

Rationale: `PasteLogic.detect` is on-device and needs no model; showing it only inside a fake decision app hides it.

First read `Features/Presets/ComposerSuggestionLogic.swift` (`visible(...)`), `Features/Presets/ComposerSuggestionsRow.swift`, `Features/Chat/Composer.swift` and `ChatViewModel.pasteOffered` (grep it). The pasted block comes from `PasteOfferLogic.pastedText(from:to:)`. The clipboard is NEVER read before the user pastes (reading triggers the system "Allow Paste" alert; see the `ClipboardLauncher` doc comment), so detect only on text that is already in the composer.

Design (smallest that works):
1. Add `case detected(PasteKind)` to `ComposerSuggestion` (id `"detected"`). In `ComposerSuggestionLogic.visible`, in the "fresh paste in the composer" branch only, put `.detected(kind)` first when `PasteLogic.detect(pastedText) != .text`. Pass the pasted text through `ComposerSuggestionState` as a new field (default `""`), fed from where `pasteOffered` is set. Pure function, so test it.
2. `ComposerSuggestionsRow`: render `.detected` as the same chip type the row already uses, labelled `PasteLogic.title(kind)` (e.g. "JSON"), symbol per kind. Tapping opens a sheet.
3. Sheet: a `NavigationStack { List { PasteCard(state:) } }` with a Close button (`Button(role: .close)`) and `.presentationDetents([.medium, .large])`. Reuse `PasteCard` as is (it already renders a native `Section` of rows; its id `paste-card` stays, now inside the sheet).
4. Remove the paste app: delete the `"paste"` object from `catalog/decision-apps.json`; delete `DecisionAppsLogic.pasteAppID` and the `PasteCard` line at `DecisionRunnerScreen.swift:29`; update the catalog test to `["email-triage", "receipt-sort", "traffic-sign", "tone-check"]` and count 4; fix the runner's placeholder at `DecisionRunnerScreen.swift:20` only if it names removed apps (it says "Paste an email, a policy, an incident…" for the custom decision: leave it).
5. Rewrite `UITests/PasteAppTests.swift` as a composer flow, or delete it and fold one test into an existing composer UITest: paste a JSON string over 24 characters (`PasteOfferLogic.minInserted`) into the composer, expect the "JSON" chip, tap it, expect `paste-card`; plain text shows no chip. Keep the Recent test only if it still has a home (it tests the Apps toolbar: move it into `UITests/DecisionsTests.swift` using `email-triage`). The class and file name `PasteAppTests` must go (it names a removed app).

**Verify**: `grep -rn "pasteAppID\|apps-tile-paste\|\"paste\"" Features Tests UITests catalog` → no matches. `scripts/native-ratchet.sh` → exit 0. `scripts/source-check.sh` → exit 0. Push (`feat(ui): show what a paste is in the composer, drop the Paste app`) and read CI → success.

### Step 7: "Save as app" for a custom decision

Create `Features/Apps/SavedDecisionApp.swift`, copying the `DecisionRunRecord` pattern:
```swift
@Model final class SavedDecisionApp {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var appJSON: Data                 // an encoded DecisionApp
    init(app: DecisionApp, createdAt: Date = Date()) throws { ... JSONEncoder().encode(app) }
    var app: DecisionApp? { try? JSONDecoder().decode(DecisionApp.self, from: appJSON) }
}
```
Register it in `Core/Records.swift:222-223` (add `SavedDecisionApp.self` to the `for:` list). A decode failure yields `nil` and the row is skipped (decode-safe).

In `AppsLogic` (pure, tested):
```swift
/// Builds the app a custom decision becomes: id "saved-<uuid>", question ids "q1", "q2" ..., result line "{q1}. {q2}.".
/// Returns nil with a message from DecisionAppsLogic.problem(with:) or an empty title.
static func makeApp(title: String, state: String, questions: [QuestionDraft], id: UUID) -> Result<DecisionApp, AppsSaveError>
```
Map `QuestionDraft.Kind` (`yesNo`, `choice`, `rubric`) to `DecisionApp.Question.Kind` (`yesNo`, `choice`, `score`) and split `QuestionDraft.list` (comma or line separated; reuse whatever splitter `DecisionsLogic` already uses for requests, grep `list` in `DecisionsLogic.swift`; do not write a second one). Defaults: `symbol "slider.horizontal.3"`, `inputHint` "Paste or snap, then Run", `acceptsImages true`, `preferredModel`/`fallbackModel` from `DecisionsLogic.defaultModelID`, `samples` = one sample from `state` when non-empty. Always run `DecisionAppsLogic.problem(with:)`; return its text as the error.

UI (in `DecisionRunnerScreen`, custom decision only, `store.app == nil`): a toolbar `Menu`/button "Save as app" (`Label("Save as app", systemImage: "square.and.arrow.down")`, id `decisions-save-app`) shown when there is at least one question; it opens a system `.alert("Save as app", isPresented:)` with a `TextField("Name", text:)`, Cancel and Save. On error show `ErrorLabel` in the form. Insert the record through `DecisionsStore` (it already holds `context`); add `func saveApp(named:)` returning the error text or nil, and have the Apps list read saved apps with `@Query(sort: \SavedDecisionApp.createdAt, order: .reverse)` in `AppsScreen`, passing decoded apps to `AppsLogic.sections(bundled:saved:)`. Delete: `.swipeActions { Button(role: .destructive) {...} label: { Label("Delete", systemImage: "trash") } }` on saved rows only (needs the record, so `AppRow` for `.saved` carries the `SavedDecisionApp` and the swipe lives in `AppsScreen`). Update `DecisionsStore.restore(_:)` and the `.saved(id)` route to look in saved apps as well as bundled ones (a `savedApps` array on the store, set from the screen's query, keeps the store free of SwiftUI).

**Verify**: `scripts/source-check.sh` → exit 0; `scripts/native-ratchet.sh` → exit 0. Push (`feat(app): save a custom decision as an app`), CI → success with Core and logic coverage at 100%.

### Step 8: Signed-out state ("Sign in to run")

Decision apps need a cloud decision model, so signed out today shows an empty model pill and a "Choose a model." blocker. Instead:
- `AppsScreen` passes `app.account.state.isSignedIn` (existing extension, `Features/Services/AccountService.swift:28`) into `AppsLogic.row(_:signedIn:)` (step 2 already shows "Sign in to run" as the subtitle).
- `DecisionsStore`: add `var isSignedIn = true` and, in `blocker`, return `AppsLogic.signInSubtitle` first when `!isSignedIn`. `AppsSheet` sets it with `.onChange(of: app.account.state.isSignedIn, initial: true) { store.isSignedIn = $1 }`.
- `DecisionRunnerScreen`: hide the model pill toolbar item when `!store.isSignedIn` (no dead picker). The bottom bar's existing `accessory` already shows `store.blocker` as the reason Run is off.
- Out of scope, mention in the report as follow-up: running a decision app signed out through a chat model.

**Verify**: store test (Test plan) passes in CI; `grep -rn "isSignedIn" Features/Decisions Features/Apps` shows the three uses above.

### Step 9: UI tests, ratchet, docs, evidence

- Update UI tests for the new rows: `UITests/DecisionsTests.swift:20` (`apps-tile-custom` still exists), the Extract test (`apps-extract` id kept), `PhotoDecisionTests`, `ScreenshotTests` ids (`apps-tile-email-triage`, `-receipt-sort`, `-traffic-sign`, `-custom` unchanged). Add one UI test in `UITests/DecisionsTests.swift`: sections exist and Custom decision is the first row of "Decide" (check `app.buttons["apps-tile-custom"]` precedes `apps-tile-email-triage` by `frame.minY`), and a save flow: open custom, tap sample "Email" (id `decisions-sample-Email`), tap `decisions-save-app`, name it, Save, go back, expect `apps-saved-*` exists, swipe-delete it.
- Run `scripts/native-ratchet.sh --update` and commit the (equal or lower) baseline: the old `AppsScreen` hits move out.
- `PLAN.md`: rewrite the "Apps (D29)" paragraph (line ~174): "four bundled apps (email triage, receipt sort, traffic sign, tone check)", one sectioned list ("Read & extract", "Decide") from `AppsLogic`, saved custom decisions (SwiftData `SavedDecisionApp`), "Sign in to run" state, and Paste: "`PasteLogic.detect` runs in the composer after a paste and shows a chip that opens the details; it is no longer an app". Fix D29's table line (line ~47: "Decisions, Paste and Extract are native apps") to drop "Paste". Delete any Open work line you finish (check "Apps" section, line ~272: AP6 mentions "Screenshots of Decisions, Paste and Extract": reword to the new set). Add one Open work line: "Decision apps signed out through a chat model."
- Push (`docs(plan): Apps is one list, paste detection moves to the composer [skip ci]` only if docs-only; the UI test and baseline changes need CI, so do not skip), read CI, then dispatch UI evidence once on main: `gh workflow run verify-ui.yml --ref main -f journeys=<ids from the skill> -f flows=DecisionsTests,ExtractTests,PhotoDecisionTests` and look at the Apps screenshots (light and dark) for: sections, no manual chevron, no flash of the previous run when opening an app, lock/sign-in row state.

**Verify**: CI success; `performAccessibilityAudit()` flows green; `grep -rn "Paste app\|apps-tile-paste" PLAN.md Features Tests UITests` → no matches.

## Test plan

New file `Tests/Features/AppsLogicTests.swift` (Swift Testing, copy the structure of `Tests/Features/DecisionAppsLogicTests.swift`; load real apps with `try DecisionAppsLogic.load()`):
- sections: order is "Read & extract" then "Decide"; Custom decision first in "Decide", then saved (given order), then bundled in catalog order; an empty `saved` adds no entries; a section with no entries is omitted.
- rows: each entry's title, symbol, identifier (`apps-tile-email-triage`, `apps-tile-custom`, `apps-extract`, `apps-saved-<id>`); signed out: decision/custom/saved rows have `needsSignIn == true` and subtitle "Sign in to run"; Extract never does.
- every bundled app and symbol still valid (existing `everyAppSymbolIsAnSFSymbol`, `everyAppBuildsARequestTheServerAccepts` keep passing for the 4 remaining apps).
- `makeApp`: yes/no, choice and score drafts map to the right kinds; list splitting matches what the request uses; result line is `{q1}. {q2}.` and passes `problem(with:)`; invalid drafts (no questions, one choice option, 11 levels, empty title) return the exact `problem` text or the title error; question ids unique.
- `SavedDecisionApp`: round trip of an app through `appJSON`; corrupt `appJSON` gives `nil` (exercise in `DecisionsStoreTests` with the in-memory container pattern there).
- `DecisionsStoreTests`: `saveApp(named:)` inserts one record and returns nil; invalid returns the problem text and inserts none; `isSignedIn = false` makes `blocker == "Sign in to run"`; `restore` finds a saved app by id; `restore` of a record whose app no longer exists (a cut app id) falls back to the custom form without crashing.
- Composer: in the `ComposerSuggestionLogic` tests, a fresh paste of valid JSON yields `.detected(.json)` first; plain text yields no `.detected`; typing (not a paste) yields none.
- Why these tests: they fail if the section order, the sign-in state, or the validation gate changes, which are the behaviors users and the server depend on.

Verification: CI `tests` job → all pass, coverage gate 100% on Core and logic files, including the new `AppsLogic.swift` and `SavedDecisionApp` (avoid `?? fallback` autoclosures that no test reaches).

## Done criteria

ALL must hold:
- [ ] CI on `main` for the final commit: success (build, tests, coverage gate, native ratchet, source check, gitleaks)
- [ ] `Features/Apps/AppsScreen.swift` exists and `Features/Decisions/AppsScreen.swift` does not
- [ ] `grep -rn "AppTile\|tiles(for\|AppsDestination\|pasteAppID\|incident-triage\|policy-check" Features Tests UITests catalog` returns no matches
- [ ] `python3 -c "import json;print(len(json.load(open('catalog/decision-apps.json'))['apps']))"` prints `4`
- [ ] `AppsScreen`/`AppRow` contain no `chevron`, no `.foregroundStyle(.red)`, no `Spacer()` row hacks
- [ ] `Features/Presets/presets.json` "decide" preset unchanged
- [ ] `PLAN.md` "Apps (D29)" and D29 table line updated; no stale mention of the Paste app or the cut apps
- [ ] `scripts/native-baseline.txt` not higher than before
- [ ] No files outside the in-scope list modified (`git status`, `git diff --stat 47c564b..HEAD`)
- [ ] `plans/README.md` status row updated

## STOP conditions

Stop and report back (do not improvise) if:
- Code at the "Current state" locations does not match the excerpts.
- `PasteCard` or `PasteLogic.detect` has a consumer other than `DecisionRunnerScreen.swift:29` (step 1), or the composer's paste offer cannot hand the pasted text to `ComposerSuggestionLogic` without reading the system pasteboard (it must not: that shows the "Allow Paste" alert).
- A cut app id (incident-triage, policy-check, paste) is used by a Journey, screenshot or workflow you were not told about.
- Opening an app flashes the previous run's state after the `AppRunnerEntry` approach (step 9 screenshots) and you cannot fix it with a pure-state change in two attempts.
- `DecisionApp` cannot be made `Hashable` without changing its `Codable` shape.
- The coverage gate fails on a line you cannot cover by a test or by rewriting the fallback.
- A step's verification fails twice after a reasonable fix attempt.
- A fix needs a file outside the in-scope list (especially `Core/` beyond the one schema entry, or `project.yml`).

## Maintenance notes

- Adding an app later is: one `AppEntry` case, one case in `AppsLogic.sections` and `row`, one route. Plan 002 (Scan Text) adds `scanText` to "Read & extract" this way.
- Old `DecisionRunRecord`s whose `appID` was cut (incident-triage, policy-check, paste) reopen as a custom decision with no questions. The project has no users, so no migration; reviewers should confirm `restore` does not crash on them (tested).
- Review closely: the route and `started` guard in `AppRunnerEntry` (state reset vs restore), the SwiftData schema entry (a model added to the schema without a migration is fine only because the store is early-stage), the composer hook's no-pasteboard-read rule, and that `ErrorLabel` replaced every hand-colored error in the touched files.
- Deferred: running decision apps signed out through a chat model (needs a prompt-and-parse path, not the `/decisions` endpoint); an iPad two-column Apps layout; Shortcuts actions for apps (AP1b in PLAN.md).
- The "decide" preset and `decision-helper` skill stay: they are a conversational pros/cons helper available signed out, not the calibrated cloud decision model.
