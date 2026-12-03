# Plan 005: One card surface, scaled sizes, and a ratchet that sees them

> **Executor instructions**: Follow this plan step by step. Run every
> verification command and confirm the expected result before moving to the
> next step. If anything in the "STOP conditions" section occurs, stop and
> report, do not improvise. When done, update the status row for this plan
> in `plans/README.md` (skip if that file does not exist, or if a reviewer told you they maintain the index).
>
> **Drift check (run first)**: `git diff --stat 47c564b..HEAD -- Design Features scripts AGENTS.md PLAN.md`
> If any in-scope file changed since this plan was written, compare the
> "Current state" excerpts against the live code before proceeding; on a
> mismatch, treat it as a STOP condition.

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW (visual drift of a few points of radius; no logic)
- **Depends on**: none
- **Category**: tech-debt
- **Planned at**: commit `47c564b`, 2026-12-03

## Why this matters

AGENTS.md says the app should look like a stock iOS 26 app and CI enforces it with `scripts/native-ratchet.sh`. The ratchet only
matches `RoundedRectangle(cornerRadius`, so the codebase's modern spelling `.rect(cornerRadius:)` (19 uses in App/Features/Design),
`.font(.system(size:))` and fixed `.frame(width: N)` slip through. Result: five inline "cards" (tool approval, queued message,
attachment card, attachment chip, code block) are each hand-drawn with different radii (8, 10, 12, 14, 16, 18) and fills, and some
fixed widths do not follow Dynamic Type. This plan puts the inline card look in one modifier, replaces unscaled sizes,
and widens the ratchet so the drift cannot return. The baseline in `scripts/native-baseline.txt` currently holds one line
(`Features/Chat/Composer.swift:1`), so it is cheap to re-measure.

## Current state

Read these yourself before editing; the excerpts are from commit 47c564b.

- `scripts/native-ratchet.sh:11` (the pattern, line 11 of the script):
  `PATTERN='ARColor\.|\.font\(\.ar|RoundedRectangle\(cornerRadius|Capsule\(\)|\.onTapGesture|\.shadow\(|ARIconButton|ARSearchField|ARChip|ARSectionTitle'`
  It greps `App Features Design`, writes `file:count` lines, fails when a file's count exceeds its baseline line, and `--update` rewrites the baseline.
- `.github/workflows/gitleaks.yml:41` runs it (step "Native-first ratchet": `run: bash scripts/native-ratchet.sh`). Leave it there.
- `Design/ARTheme.swift:4-15` holds the tokens: `radius = 10`, `radiusLarge = 14`, `radiusXL = 24`, `pagePadding`, `controlSize = 44` ("Read it through @ScaledMetric"), `composerRowHeight = 48`.
  Only 4 call sites use a radius token (QueuedMessagesView:48, MarkdownTheme:144, StatusBanner:30, MentionSuggestions:58).
- Hand-drawn card backgrounds today (all `Features/`):
  - `Chat/ToolApprovalCard.swift:24-26`: `.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))`; ids `tool-approval.inline*`.
  - `Chat/QueuedMessagesView.swift:48`: `.background(Color(.secondarySystemBackground), in: .rect(cornerRadius: ARTheme.radiusLarge))`; ids `chat.queue.*`.
  - `Chat/MarkdownTheme.swift:144`: code block, `.background(Color(.secondarySystemBackground), in: .rect(cornerRadius: ARTheme.radius))`.
  - `Attachments/AttachmentCard.swift:19-22`: `.padding(10).frame(maxWidth: 300, alignment: .leading).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14)).contentShape(.rect(cornerRadius: 14))`.
  - `Attachments/AttachmentViews.swift:66`: composer chip, `.frame(minHeight: 44).background(.quaternary, in: .rect(cornerRadius: 14))`; id `attachment-chip.<filename>`.
- Other `.rect(cornerRadius:)` that are image clips, a message bubble, or glass shapes (not cards): `AttachmentCard.swift:47` (8), `AttachmentViews.swift:48` (8) and `:136` (16),
  `Decisions/DecisionPhotoSection.swift:100` (10), `Decisions/DecisionCameraView.swift:76` (12), `Chat/MessageViews.swift:65` (user bubble, 18),
  `Threads/ThreadSidebar.swift:186` (10, selection highlight), `ModelPicker/ModelLabel.swift:25` and `Design/SettingsIcon.swift:22` (proportional to a scaled size),
  glass shapes `Chat/Composer.swift:177-178`, `Design/StatusBanner.swift:30`, `Chat/MentionSuggestions.swift:58`.
- Fixed frames that do not scale (matches of `\.frame\(width: ?[0-9]` and `\.system\(size` in App/Features/Design):
  `Decisions/DecisionPhotoSection.swift:99` (`.frame(width: 88, height: 88)`), `Hub/ModelRow.swift:80` (progress bar `.frame(width: 56)`),
  `Settings/Pages/ResponseCustomizationSettings.swift:93` (`.frame(width: 110)` on a trailing number field), `Chat/MarkdownTheme.swift:65` (quote bar `width: 3`) and `:140` (scroll-fade `width: 56`),
  `Threads/ThreadMenuPreview.swift:25` (`width: 300`), `Chat/SourcesView.swift:16` (`.font(.system(size: size * 0.5, weight: .semibold))`),
  and four 44 pt hit-area frames (`Chat/ChatScreen.swift:57`, `Attachments/AttachmentViews.swift:22` and `:60`, `Chat/ChatScreen.swift` toolbar plus). 44 is the HIG minimum, so those stay.
- Exemplar of the scaled pattern: `Design/SettingsIcon.swift:15-16` and `Features/ModelPicker/ModelLabel.swift:55-56`: `@ScaledMetric(relativeTo: .body) private var side: CGFloat = 29`.
- Tile colors: `Design/ARPalette.swift` header says "system colors for the Settings tiles" and `extension SettingsDestination { var tileColor: Color }` returns one system color per page.
  They are used only through `SettingsIcon(glyph:color:)` in `Features/Settings/SettingsScreen.swift:44`, `Features/Settings/Pages/AboutSettings.swift:15,35`, `Design/ListRow.swift:75` (preview).
  AGENTS.md:56 says "No per-icon tinting and no custom palettes for chrome". These contradict unless the exception is written down. PLAN.md:180 already describes "a tile color per page".
- Conventions: AGENTS.md "Design rule: native first" ("A custom view needs a reason the system one can't meet, written in one comment"; "no hand-made cards"). There is no system inline card
  for content in a scroll view (List rows are full width and grouped), so one shared custom modifier is the allowed form. `scripts/source-check.sh` requires unique Swift file names across the repo.
- Coverage gate (`scripts/coverage-gate.sh`) gates Core, `Features/*Logic.swift`, `*Store.swift`, `*Model.swift`; view files and `Design/` are not gated. The modifier carries no logic, so it needs no unit test.

## Commands you will need

No local Xcode. CI is the gate (AGENTS.md "Hard rules"). Do not run xcodebuild, swift build, node, bun or docker.

| Purpose | Command | Expected on success |
|---|---|---|
| Ratchet | `bash scripts/native-ratchet.sh` | exit 0, prints `custom-UI hits: N (baseline M)` with N <= M |
| Re-baseline | `bash scripts/native-ratchet.sh --update` | prints `baseline updated: N hits` |
| Source check | `bash scripts/source-check.sh` | exit 0, no `::error` |
| Secrets | `gitleaks git .` (if installed) | no leaks |
| Push and CI | `git pull --rebase origin main && git push origin HEAD:main`, then `gh run list --workflow CI --branch main -L 1` | latest run `completed success` |
| CI failure | `gh run view <id> --log-failed` | read and fix as a new commit |
| UI evidence | `gh workflow run verify-ui.yml --ref main -f journeys=composer -f flows=QueueTests,AttachmentTests,ApprovalResumeTests` | run passes; audit has no new findings |

Journey ids are the class names without "Journey", lowercased (see `.claude/skills/verify-anyrouter-ios/SKILL.md`). Existing journeys: Composer, Drawer, Hub, ModelPicker, ResponseDetails, Settings, Theme.

## Suggested executor toolkit

- Read `.claude/skills/verify-anyrouter-ios/SKILL.md` before Step 6 (how to dispatch verify-ui and read screenshots).
- The `ios-design` skill, if available, for a final look at the screenshots against the HIG.

## Scope

**In scope** (the only files you should modify or create):
- `Design/CardSurface.swift` (create)
- `Design/ARTheme.swift` (one new token)
- `Features/Chat/ToolApprovalCard.swift`, `Features/Chat/QueuedMessagesView.swift`, `Features/Chat/MarkdownTheme.swift`
- `Features/Attachments/AttachmentCard.swift`, `Features/Attachments/AttachmentViews.swift`
- `Features/Chat/MessageViews.swift`, `Features/Decisions/DecisionPhotoSection.swift`, `Features/Decisions/DecisionCameraView.swift`
- `Features/Hub/ModelRow.swift`, `Features/Settings/Pages/ResponseCustomizationSettings.swift`, `Features/Chat/SourcesView.swift`
- `scripts/native-ratchet.sh` (pattern only), `scripts/native-baseline.txt` (regenerated, never hand-edited)
- `AGENTS.md` (one sentence, Step 5), `PLAN.md` (only if a described behavior changes)

**Out of scope** (do NOT touch):
- Glass shapes: `Composer.swift`, `StatusBanner.swift`, `MentionSuggestions.swift`. AGENTS.md allows `.glassEffect` on custom floating controls. They stay and are baselined.
- `Design/SettingsIcon.swift`, `ModelLabel.swift`: radius is proportional to a scaled size on purpose. Stay and are baselined.
- Any accessibility identifier, label or test file. Ids must be byte-identical before and after.
- `.github/workflows/*` (the ratchet already runs in gitleaks.yml), `project.yml`, `Core/`, the 44 pt hit-area frames.
- Any file under `.claude/worktrees/` (untracked agent worktrees; the ratchet does not scan them).

## Git workflow

Trunk-based (AGENTS.md "Workflow"): work on main in your own clone, no PR.
- Commits: `type(scope): subject`, simple English, example from log: `fix(ui): system padding above the Chat / Task switch (fixes #76)`.
  Suggested: `refactor(design): one card surface for inline cards`, `refactor(ui): scale fixed sizes with Dynamic Type`, `ci: native ratchet sees .rect radii, system sizes and fixed widths`, `docs: say where tile colors are allowed`.
- Every commit ends with the line `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Never force-push. Pull --rebase before each push. Push once at the end of Step 5, not per file (builds queue on the 5 macOS runners). Use `[skip ci]` only on the docs-only commit.
- Never name the reference app, its publisher or its domain in any file, message or comment (CI fails on it).

## Steps

### Step 1: Add the card surface

Create `Design/CardSurface.swift` (name is unique in the repo; confirm with `git ls-files | grep -i CardSurface`, expect no output first).
Target shape:

```swift
import SwiftUI

extension View {
    /// An inline card inside a scroll view (a tool approval, a queued message, a file, a code block). A custom surface
    /// because the system has no card for content outside a List or Form: grouped rows are full width and tied to a list.
    /// One radius and one fill, so every card in a chat looks the same. Padding stays with the caller.
    func cardSurface() -> some View {
        background(Color(.secondarySystemBackground), in: .rect(cornerRadius: ARTheme.radiusLarge))
    }
}
```

Add one token to `Design/ARTheme.swift` after `radiusLarge`: `/// The user's message bubble, rounder than a card so the two read as different things.` `static let radiusBubble: CGFloat = 18`.

**Verify**: `bash scripts/source-check.sh` → exit 0. `grep -n "radiusBubble" Design/ARTheme.swift` → one line.

### Step 2: Migrate the five cards

For each file below replace the hand-drawn `.background(..., in: .rect(cornerRadius: ...))` with `.cardSurface()`; keep every other modifier and every `accessibilityIdentifier` exactly as is.
- `ToolApprovalCard.swift:26` → `.cardSurface()`.
- `QueuedMessagesView.swift:48` → `.cardSurface()`.
- `MarkdownTheme.swift:144` → `.cardSurface()` (radius goes 10 → 14; the code block is a card).
- `AttachmentCard.swift:21-22` → `.cardSurface()` then `.contentShape(.rect(cornerRadius: ARTheme.radiusLarge))` (the fill goes from tertiarySystemFill to secondarySystemBackground, on purpose: one fill for cards).
- `AttachmentViews.swift:66` (chip) → `.cardSurface()`.

Then give the non-card radii a token so no literal radius is left on a card or clip:
- `MessageViews.swift:65` → `in: .rect(cornerRadius: ARTheme.radiusBubble)`.
- `AttachmentCard.swift:47`, `AttachmentViews.swift:48`, `DecisionPhotoSection.swift:100` → `.clipShape(.rect(cornerRadius: ARTheme.radius))` (8 and 10 become 10).
- `AttachmentViews.swift:136`, `DecisionCameraView.swift:76` → `.clipShape(.rect(cornerRadius: ARTheme.radiusLarge))` (16 and 12 become 14).
- Leave `ThreadSidebar.swift:186`, `ModelLabel.swift:25`, `SettingsIcon.swift:22`, glass shapes (see Out of scope).

**Verify**: `git diff -U0 | grep '^[-+].*accessibilityIdentifier'` → no output (ids untouched).
`grep -rn "cardSurface()" Features | wc -l` → 5. `grep -n "secondarySystemBackground" Features/Chat/ToolApprovalCard.swift Features/Chat/QueuedMessagesView.swift Features/Chat/MarkdownTheme.swift` → no output.

### Step 3: Scale the fixed sizes

For each, add the property to the view that uses it, `@ScaledMetric(relativeTo: .body) private var <name>: CGFloat = <old value>`, and use it. Match `SettingsIcon.swift:15`.
- `DecisionPhotoSection.swift:99`: `photoSide` = 88 → `.frame(width: photoSide, height: photoSide)`.
- `ModelRow.swift:80`: `progressWidth` = 56 → `.frame(width: progressWidth)`. The property goes on the struct that owns the `progress` computed view.
- `ResponseCustomizationSettings.swift:93`: `fieldWidth` = 110 → `.frame(width: fieldWidth)` (id `settings-max-tokens` unchanged).
- `MarkdownTheme.swift:65` (quote bar, 3) and `:140` (fade, 56): these live in a `MarkdownUI` theme closure where a property wrapper may not be available. If a `@ScaledMetric` property fits the enclosing view, use it for the 56; the 3 pt bar is a rule line, leave it. Whatever is left stays and is baselined with a one-line comment above it saying why (rule line / gradient fade).
- `ThreadMenuPreview.swift:25` (width 300): a context-menu preview size, not text; leave and baseline.
- `SourcesView.swift:16`: `.font(.system(size: size * 0.5, weight: .semibold))`. If `size` is a fixed icon size passed by callers, replace with `.font(.caption2.weight(.semibold))` only if the letter still fits the circle at the default size (check the callers' `size` values with `grep -rn "FaviconView(" Features`); otherwise leave, baseline, and note it in the commit body.

**Verify**: `grep -rnE '\.frame\(width: ?[0-9]' Features/Decisions Features/Hub Features/Settings` → no output.

### Step 4: Extend the ratchet, then re-baseline

Only now edit `scripts/native-ratchet.sh` line 11. Append to the end of the PATTERN (inside the quotes):
`|\.rect\(cornerRadius|\.cornerRadius\(|\.system\(size|\.frame\(width: ?[0-9]`
Do not change anything else in the script.

Run `bash scripts/native-ratchet.sh`. It should now FAIL for files whose remaining hits are not in the old baseline. That is expected. Review the failing list: every remaining hit must be one of the justified leftovers named in Steps 2-3 (glass shapes, proportional radii, 44 pt hit areas, rule line, fade, menu preview width, favicon letter, ThreadSidebar highlight). If a hit is a card or a clip you missed, convert it instead of baselining it. Then:
`bash scripts/native-ratchet.sh --update` and commit `scripts/native-baseline.txt` with the script change.

Expected size: roughly 15 remaining hits across about 12 files (the unmigrated set was 33 matches in 19 files before Steps 2-3). The baseline will be higher than the old one-line file because the pattern is wider; that is a re-measure, not a regression. State the before and after counts in the commit body.

**Verify**: `bash scripts/native-ratchet.sh` → exit 0 and `custom-UI hits: N (baseline N)`. `grep -c . scripts/native-baseline.txt` → fewer lines than 19.
`grep -rn "rect(cornerRadius: [0-9]" Features Design` → only `ThreadSidebar.swift`.

### Step 5: Write the tile-color rule, push, read CI

In `AGENTS.md` line 56 ("Look: ... No per-icon tinting and no custom palettes for chrome."), append one sentence:
"The one exception is the icon tile of a Settings row: `SettingsIcon` with `SettingsDestination.tileColor` (one system color per page, like iOS Settings), used only in Settings rows."
Do not edit `Design/ARPalette.swift`; its header already says the same. PLAN.md:180 already matches; in the same section add nothing unless Step 2 changed behavior you can describe in a clause ("inline cards share `cardSurface()`").

Run `bash scripts/source-check.sh && bash scripts/native-ratchet.sh && (gitleaks git . || true)`, commit in the groups named under "Git workflow", `git pull --rebase origin main`, `git push origin HEAD:main`.
Then `gh run list --workflow CI --branch main -L 1`; wait with `gh run watch <id>`.

**Verify**: latest CI run on your commit (or a later one) is `completed success`. On failure: `gh run view <id> --log-failed`, fix as a new commit (red main blocks every lane).

### Step 6: Look at it

Dispatch once: `gh workflow run verify-ui.yml --ref main -f journeys=composer,settings -f flows=QueueTests,AttachmentTests,ApprovalResumeTests` (add `-f ipad=true` if you want iPad). Download the evidence as the skill describes and read the screenshots of: a queued message, an attachment chip and card, a tool approval card, a code block, the Response settings page.

**Verify**: the run passes; `audit.tsv` has no new finding; the five cards share one radius and fill; nothing is clipped at the largest Dynamic Type used by the journeys. If a card now has too little contrast against the page (secondarySystemBackground on systemBackground in dark mode), STOP and report; do not pick a new color yourself.

## Test plan

- No new unit test: `cardSurface()` is a view modifier with no logic, and `Design/` and view files are outside the coverage gate. Do not add a test that only asserts a constant.
- The behavior that matters is that the ratchet fails when someone adds a new `.rect(cornerRadius:)` or fixed width. Prove it once by hand and do not commit the proof: add `.frame(width: 77)` to any view, run `bash scripts/native-ratchet.sh` → exit 1 with `::error file=...`; then `git checkout -- <file>`.
- Existing UI flows cover the migrated views by accessibility id: `UITests/QueueTests.swift` (`chat.queue.*`), `UITests/AttachmentTests.swift` (`attachment-chip.*`), `UITests/ApprovalResumeTests.swift` (`tool-approval.inline.*`). They must pass unchanged. For the structure of any new journey step, copy `UITests/Journeys/ComposerJourney.swift`; none is required here.

## Done criteria

ALL must hold:

- [ ] `bash scripts/source-check.sh` exits 0
- [ ] `bash scripts/native-ratchet.sh` exits 0 and the PATTERN in the script contains `\.rect\(cornerRadius`, `\.cornerRadius\(`, `\.system\(size`, `\.frame\(width: ?[0-9]`
- [ ] `Design/CardSurface.swift` exists; `grep -rn "cardSurface()" Features | wc -l` is 5
- [ ] `grep -rn "secondarySystemBackground" Features/Chat Features/Attachments` returns no card backgrounds
- [ ] `git diff 47c564b..HEAD | grep -E '^[-+].*accessibilityIdentifier'` returns no output
- [ ] AGENTS.md states the Settings-tile exception in one sentence
- [ ] Only in-scope files changed (`git diff --stat 47c564b..HEAD`), and `git status` shows no stray files
- [ ] CI on main is green for the final commit; the verify-ui run in Step 6 passed
- [ ] `plans/README.md` status row updated, if that file exists

## STOP conditions

Stop and report back (do not improvise) if:

- Any "Current state" excerpt does not match the live file (the drift check shows changes in in-scope paths).
- `grep -rn "cardSurface" .` already finds a definition (someone added one; reconcile instead of duplicating).
- Step 4's `--update` would record more than about 25 hits, or a hit you cannot justify with a reason from this plan.
- A step's verification fails twice after a reasonable fix attempt, or CI stays red after two fix commits.
- A migration needs a new accessibility id or changes an existing one, or needs a file outside the in-scope list (for example a MarkdownUI theme API forces a change in another file).
- The Step 6 screenshots show a card with poor contrast, clipped text, or a failed accessibility audit.
- Any message, comment or file you write would name the reference app, its publisher, a secret, or a personal path.

## Maintenance notes

- New inline card in a scroll view: use `.cardSurface()`; inside a List or Form, use the system row instead. If a future card needs another fill, change the one modifier, not the call site, and say why in its comment.
- The ratchet now flags any new `.rect(cornerRadius:)`, `.system(size:)` and `.frame(width: N)`. The baseline records justified leftovers; when converting one later, run `--update` and commit the lower number. The pattern is a line-level grep, so `.frame(width: someValue)` with a variable passes, which is the intent.
- Reviewer: check the diff for unchanged identifiers, that the remaining hits each have a reason, and the screenshots for radius and fill consistency. Radii change by 2 to 6 pt on attachments and code blocks; that is deliberate.
- Deferred: a source-check rule that limits `tileColor` to Settings files (the AGENTS.md sentence is enough for now); converting the proportional radii in `SettingsIcon` and `ModelLabel` to a token; the 44 pt hit-area frames could read `ARTheme.controlSize` through `@ScaledMetric`.
