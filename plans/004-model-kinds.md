# Plan 004: Classify every catalog model by kind and list them from one fetch

> **Executor instructions**: Follow this plan step by step. Run every
> verification command and confirm the expected result before moving to the
> next step. If anything in the "STOP conditions" section occurs, stop and
> report — do not improvise. When done, update the status row for this plan
> in `plans/README.md` — unless a reviewer dispatched you and told you they
> maintain the index (if `plans/README.md` does not exist, skip this).
>
> **Drift check (run first)**: `git diff --stat 47c564b..HEAD -- Engines/AnyRouter Features/ModelPicker Features/Decisions Features/Services Features/Extract Core/Contract.swift App/DemoData.swift App/AppState.swift Tests/Engines/AnyRouter Tests/Features`
> If any in-scope file changed since this plan was written, compare the
> "Current state" excerpts against the live code before proceeding; on a
> mismatch, treat it as a STOP condition.

## Status

- **Priority**: P2
- **Effort**: L (three phases; each ends green on CI and can ship alone)
- **Risk**: MED (touches the cached `ModelDescriptor` contract and the picker)
- **Depends on**: none
- **Category**: direction / tech-debt
- **Planned at**: commit `47c564b`, 2026-12-03

## Why this matters

The catalog already carries more than chat models, but `ModelKind.classify` returns `.chat` for
everything it does not recognise, so an image-output or audio-output model would appear in the chat picker and fail
when chosen. Each new kind today also costs a parallel code path: a second HTTP fetch (`decisionModels()` calls
`GET /models` again), a dedicated `decisionModels` array and `refreshDecisionModels` on `ModelStore`, and
ternaries on a two-case `ModelRequirement.Kind`. After this plan there is one fetch, one list per kind, one
requirement type that names a kind plus the inputs it needs, and adding the next kind is an enum case plus a test.

## Current state

Files (all opened and read at 47c564b):

- `Engines/AnyRouter/ModelKind.swift` — the enum and the classifier:

```swift
// Engines/AnyRouter/ModelKind.swift:4-20
enum ModelKind: String, Codable, Sendable, CaseIterable {
    case chat, embedding, rerank, decision
    static func classify(category: String?, outputModalities: [String], capabilities: [String], supportedParameters: [String]) -> ModelKind {
        if capabilities.contains("systemone") || supportedParameters.contains("questions") { return .decision }
        if category == "embedding" || outputModalities.contains("embeddings") { return .embedding }
        if category == "rerank" || outputModalities.contains("scores") { return .rerank }
        return .chat
    }
}
```

- `Engines/AnyRouter/ModelsResponse.swift` — decodes `architecture.input_modalities` / `output_modalities` (lines 31-39)
  and exposes `Item.kind` (104-110). Two near-identical builders, one per kind:
  `descriptors(usable:)` filters `$0.kind == .chat` (line 121) and `decisionDescriptors(usable:)` filters
  `.decision` (line 144, builds `ModelCapabilities(["decision"])` plus `.vision` when input has `image`, lines 147-148).
  Chat capabilities go through `ModelsResponse.normalized(...)` (line 215).
- `Engines/AnyRouter/AnyRouterEngine.swift` lines 34-43: `availableModels()` and `decisionModels()` each call
  `try await fetchCatalog()` (line 45), i.e. two `GET /models` per refresh. `availableModels()` is the
  `ChatEngine` protocol method (`Core/Agent/ModelContract.swift:59`) and must stay chat-only.
- `Features/Services/DecisionsService.swift` — protocol `DecisionsService { decisionModels(); run(_:) }` and
  `AnyRouterDecisionsAdapter`. `App/DemoData.swift:686` `DemoDecisionsService` returns canned decision models.
  `App/AppState.swift:90` and `:181` assign `modelStore.decisionSource`.
- `Features/ModelPicker/ModelStore.swift` — lines 17-21 `decisionModels`, `decisionLoadFailure`, `decisionSource`;
  line 105 `await refreshDecisionModels()`; 110-118 the refresh; 125 `decisionModels = []` in `forgetCloudList()`.
  The chat cloud list is cached as `[ModelDescriptor]` JSON under `cloudListKey` (lines 8, 56-60, 96).
- `Features/ModelPicker/ModelRequirement.swift`:

```swift
// ModelRequirement.swift:5-24 (abridged)
struct ModelRequirement: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case chat, decision }
    var kind: Kind
    var needsVision = false
    static let chat = ModelRequirement(kind: .chat)
    static func decision(needsVision: Bool) -> ModelRequirement { ... }
    var allowsLocal: Bool { kind == .chat }
    func models(chat: [ModelDescriptor], decision: [ModelDescriptor]) -> [ModelDescriptor] {
        let listed = kind == .chat ? chat : decision
        guard needsVision else { return listed }
        return listed.filter { $0.capabilities.contains(.vision) }
    }
}
extension ModelStore { func listed(for requirement: ModelRequirement) -> [ModelDescriptor] { requirement.models(chat: models, decision: decisionModels) } }
```

- `Features/ModelPicker/ModelPickerSheet.swift`: `:313` `models.listed(for: requirement)`; `:316-318`
  `requirement.kind == .chat ? models.loadFailures[.anyrouter] : models.decisionLoadFailure`; `:183`, `:323`,
  `:351`, `:501` use `requirement.allowsLocal`; `:593` passes the requirement to `CloudSignInLogic`
  (`Features/ModelPicker/CloudSignInLogic.swift:29,34`).
- Callers of the requirement: `Features/Decisions/DecisionsStore.swift:85` (`.decision(needsVision: !images.isEmpty)`),
  `:92`, `:125-126` (`models.decisionModels.isEmpty` then `refreshDecisionModels()`);
  `Features/Decisions/DecisionRunnerScreen.swift:58`; `Features/Extract/ExtractSession.swift:61` (`.chat`).
- `Core/Contract.swift:5-24` `ModelDescriptor` (Codable, Hashable) has `capabilities`, `summary: String? = nil`,
  `cloud: CloudInfo? = nil`, `familyLogo: String? = nil`; no modality fields. Optional `= nil` stored properties are decoded
  with `decodeIfPresent` by the synthesized `Codable`, so adding one keeps old cached JSON readable.
- Tests that pin today's API (they change in Phase 2): `Tests/Engines/AnyRouter/ModelKindTests.swift` (classifier,
  `CatalogSample` fixtures lines 6-15, `AnyRouterEngineKindTests` 75-91), `Tests/Engines/AnyRouter/ModelListRecoveryTests.swift:24`,
  `Tests/Features/MiniAppModelChoiceTests.swift:14-62`, `Tests/Features/DecisionsStoreTests.swift:40,87,137,151,153,378`,
  `Tests/Features/DecideCostTests.swift:10`, `Tests/Engines/Tools/DecideToolTests.swift:20`.

What the API says (verified 2026-12-03, `https://anyrouter.dev/docs/api-reference/models`): `category` is one of
`text, image, audio, embedding`; the model object's only "type" field is `object: "model"` (no kind field, so the
heuristic stays the source of truth). The docs do not document `input_modalities` / `output_modalities` values. The
recorded fixture `Tests/Fixtures/anyrouter-models-live.json` shows categories `text, multimodal, embedding, rerank`, output
modalities `text, embeddings, scores`, and input modalities `text, image, video, file, audio`. No image-output or
audio-output sample exists in the repo, so image/speech/transcription rules below are **inferred**, not observed.

Conventions to match:

- Logic lives in pure types with tests, views stay thin; coverage gate is 100% lines on Core and logic files, and each
  `?? fallback` autoclosure counts as a line (AGENTS.md "Testing rules"). Avoid `??` in new code; use `if let`.
- Swift Testing in `Tests/`; model new tests on `Tests/Engines/AnyRouter/ModelKindTests.swift` (inline JSON samples in
  `CatalogSample`, `#expect`). Raw strings containing `"#` need `##"..."##`.
- Swift file names must be unique repo-wide and no type may be named `Attachment/Test/Tag/Issue`.
- AGENTS.md "Open source": never name the reference app or its publisher in any file, commit or comment.

## Commands you will need

No local Xcode for agents. CI is the gate.

| Purpose | Command | Expected on success |
|---|---|---|
| Native-UI ratchet | `scripts/native-ratchet.sh` | exit 0 (count not above `scripts/native-baseline.txt`) |
| Source rules | `scripts/source-check.sh` | exit 0 (unique file names, no banned type names, no `Color(red:` / `Color(hex` / `.foregroundColor(` in Features/) |
| Secrets | `gitleaks git .` (if installed) | no leaks |
| Push | `git pull --rebase origin main && git push origin HEAD:main` | pushed |
| Find the run | `gh run list --workflow CI --branch main -L 1` | latest run id |
| Watch | `gh run watch <id>` | completed, success |
| Failures | `gh run view <id> --log-failed` | read and fix, new commit |
| UI evidence (Phase 3) | `gh workflow run verify-ui.yml --ref main -f journeys=<ids> -f flows=<classes>` | see `.claude/skills/verify-anyrouter-ios/SKILL.md` |

Do NOT run `xcodebuild`, `swift build`, `node`, `npm`, `bun` or docker (AGENTS.md "Hard rules"). Say in your report that local
builds and tests were skipped.

## Scope

**In scope**:
- `Engines/AnyRouter/ModelKind.swift`, `Engines/AnyRouter/ModelsResponse.swift`, `Engines/AnyRouter/AnyRouterEngine.swift`
- `Core/Contract.swift` (two optional fields on `ModelDescriptor`) and new `Core/Modality.swift`. This is the data
  contract: AGENTS.md says changes to `Core/` are reviewed by lane A. Keep the change additive and say so in the commit body.
- `Features/ModelPicker/ModelStore.swift`, `ModelRequirement.swift`, `ModelPickerSheet.swift`, `CloudSignInLogic.swift`
- `Features/Services/DecisionsService.swift`, `Features/Decisions/DecisionsStore.swift`, `Features/Decisions/DecisionRunnerScreen.swift` (only if it needs the new requirement type), `Features/Extract/ExtractSession.swift`
- `App/DemoData.swift`, `App/AppState.swift` (only the `decisionSource` wiring)
- The tests listed under "Current state", plus new tests named in the Test plan
- `PLAN.md` (state text and open-work lines, see Step 13)

**Out of scope** (do NOT touch):
- Building image generation, cloud text-to-speech or speech-to-text, or an embeddings/rerank client. Phase 1 only makes
  those models **not appear in the chat picker**. See Maintenance notes for the follow-up plans.
- `Engines/Voice/*`, `Features/Voice/*`: voice has its own `VoiceModelKind` (stt/tts) and catalog. Do not merge the two.
- `project.yml`, `*.xcodeproj`, `Config/*`, workflows.
- Any visual redesign of the picker. Phase 3 adds a system control only.

## Git workflow

Trunk-based (AGENTS.md "Workflow"): work on `main`, no PR. One commit per phase minimum, conventional, simple English,
scopes `remote` / `core` / `ui`. Example style from `git log`: `fix(ci): read bundle capabilities without a limit parameter`.
End each commit with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. `git pull --rebase origin main`
before each push; push only when the code is type-checked by reading. Never force-push. A red main is your first job
next. Do not push Phase N+1 until the CI run for Phase N is green.

## Steps

### Phase 0: confirm the field names (gate)

**Step 0.** Re-fetch `https://anyrouter.dev/docs/api-reference/models` (or read the models section of
`https://anyrouter.dev/docs`) and grep recorded fixtures: `grep -ho '"category":"[a-z_]*"' Tests/Fixtures/*.json | sort -u` and
`grep -ho '"output_modalities":\[[^]]*\]' Tests/Fixtures/*.json | sort -u`.
Expected: no `type` / `kind` field on the model object other than `object: "model"`. If the API now exposes one (for
example `type: "image_generation"`), STOP condition 2 applies: add it as the first rule in `classify` and keep the rules
below as fallback. If a live `curl https://anyrouter.dev/api/v1/models` (no key needed, public list) shows image or audio
entries, copy one trimmed entry into `CatalogSample` in Phase 1 instead of the invented one.

### Phase 1: classify every kind (no API or UI change)

**Step 1.** In `Engines/AnyRouter/ModelKind.swift` extend the enum and the rules. Target shape:

```swift
enum ModelKind: String, Codable, Sendable, CaseIterable {
    case chat, embedding, rerank, decision, image, speech, transcription, other

    static func classify(category: String?, inputModalities: [String], outputModalities: [String],
                         capabilities: [String], supportedParameters: [String]) -> ModelKind {
        // order matters: decision first (it looks like text), then the specific output types, then text
        if capabilities.contains("systemone") || supportedParameters.contains("questions") { return .decision }
        if category == "embedding" || outputModalities.contains("embeddings") { return .embedding }
        if category == "rerank" || outputModalities.contains("scores") { return .rerank }
        if outputModalities.contains("image") { return .image }                  // image output, even when text is also output
        if outputModalities.contains("audio") { return .speech }
        if category == "image" { return .image }
        if category == "audio" { return inputModalities.contains("audio") && outputModalities.contains("text") ? .transcription : .speech }
        if outputModalities.contains("text") || outputModalities.isEmpty && (category == nil || category == "text" || category == "multimodal") { return .chat }
        return .other
    }
    /// Shown in a chat list? Only these.
    var isChat: Bool { self == .chat }
}
```

Rules to keep: an entry with **no metadata at all** (`{"id":"x/y"}`) stays `.chat` (existing test
`anEntryWithNoMetadataIsChat`); `multimodal` with text output stays `.chat`; a model that takes audio **and** outputs text
(an omni chat model, see the fixture's `["text","image","video","file","audio"]` input) stays `.chat` because its output is text and
its category is not `audio`. `.transcription` only comes from `category == "audio"` with audio in and text out. Unknown
output (for example `["video"]`) becomes `.other`. Simplify the final line to one readable `if` if you can; do not add `??`.

**Step 2.** Update `ModelsResponse.Item.kind` (`ModelsResponse.swift:104`) to pass `inputModalities`. Nothing else in that file
changes yet; `descriptors` keeps filtering `.chat`, so image/speech/transcription/other models are now hidden from chat.

**Step 3.** Tests in `Tests/Engines/AnyRouter/ModelKindTests.swift` (extend, same style): add inline `CatalogSample`
entries `image`, `speech`, `transcription`, `omniChat` (audio+image in, text out, category `multimodal`), `unknown`
(output `["video"]`). Mark invented samples with a comment "shape inferred, replace with a live sample". Cases: each
classifies to its kind; `omniChat` is `.chat`; `decision` still wins over an image-output entry; the existing tests still
pass after you add the new `inputModalities:` argument (update their call sites, keep their expectations); a list
containing all samples gives `descriptors(usable: true)` that holds only the chat entries.

**Verify**: `scripts/source-check.sh` exit 0; commit `feat(remote): classify image, speech and transcription models`;
push; `gh run watch` on the main run → success.

### Phase 2: one fetch, lists by kind, requirement with inputs

**Step 4.** Add `Core/Modality.swift`. A string wrapper so an unknown server value never fails a decode:

```swift
struct Modality: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    static let text = Modality(rawValue: "text"), image = Modality(rawValue: "image"), audio = Modality(rawValue: "audio")
    static let video = Modality(rawValue: "video"), file = Modality(rawValue: "file")
}
```

Add to `ModelDescriptor` (`Core/Contract.swift`, after `familyLogo`):
`var inputModalities: Set<Modality>? = nil` and `var outputModalities: Set<Modality>? = nil`. Nil means "unknown" (local
and Apple models, and cached lists written by older builds); the fields are optional so the cached JSON under
`cloudListKey` still decodes. Set to nil in every existing `ModelDescriptor(...)` call (memberwise default, no edit needed).
Test: decode a `ModelDescriptor` JSON without the new keys (copy a stored sample) and one with them; both succeed.

**Step 5.** In `ModelsResponse.swift` replace the two builders with one:

```swift
/// Every catalog entry as a descriptor, grouped by kind. `.other` is dropped here, never listed.
func descriptors(usable: Bool) -> [ModelKind: [ModelDescriptor]]
```

Per kind the existing capability rules stay: chat uses `normalized(...)`; decision keeps `ModelCapabilities(["decision"])`
plus `.vision` when input has `image`; the other kinds use `ModelCapabilities([kind.rawValue])`. Fill
`inputModalities` / `outputModalities` on every descriptor from `architecture`. Keep list order inside each kind (existing
tests assert order). Keep a convenience `chat(usable:)` only if more than one caller needs it, otherwise delete.

**Step 6.** In `AnyRouterEngine.swift`: `availableModels()` stays (protocol requirement) and returns
`models.descriptors(usable:)[.chat] ?? []` — write it as `if let`/`.flatMap`, not a `??` autoclosure, or add a test that
exercises the empty case. Replace `decisionModels()` with
`func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]]` that calls `fetchCatalog()` once.

**Step 7.** `DecisionsService`: delete `decisionModels()`; keep `run(_:)`. Add the catalog source as a separate small
protocol next to it, named for what it is:

```swift
protocol ModelCatalogSource: Sendable { func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] }
extension AnyRouterEngine: ModelCatalogSource {}
```

`DemoDecisionsService` (`App/DemoData.swift:686`) loses `decisionModels()`; add a `DemoCatalogSource` in the same file that
returns the two canned decision models under `.decision`. Update the stubs in `Tests/Features/DecideCostTests.swift:10`,
`Tests/Engines/Tools/DecideToolTests.swift:20`, `Tests/Features/DecisionsStoreTests.swift:40` to match.

**Step 8.** `ModelStore`: replace `decisionModels`, `decisionSource`, `refreshDecisionModels` with
`private(set) var listsByKind: [ModelKind: [ModelDescriptor]]`, `var catalogSource: (any ModelCatalogSource)?`,
`refreshKinds()` (same failure behavior: on error keep the old lists and set `kindLoadFailure`), and
`func models(of kind: ModelKind) -> [ModelDescriptor]`. `models` (chat, all sources) stays as is: it merges Apple and
local lists and drives defaults. `forgetCloudList()` clears `listsByKind`. Rename `decisionLoadFailure` to `kindLoadFailure`
and update `ModelPickerSheet.swift:317`. Update `AppState.swift:90` and `:181` to set `catalogSource`. Do **not** put
the by-kind lists in `cloudListKey` (that cache stays the chat list; the other kinds reload on each refresh as
decisions do today).

**Step 9.** Rewrite `ModelRequirement.swift`:

```swift
struct ModelRequirement: Equatable, Sendable {
    var kinds: [ModelKind]                    // allowed kinds, in display order; the first is the default
    var requiredInputs: Set<Modality> = []    // every listed model must accept all of these

    static let chat = ModelRequirement(kinds: [.chat])
    static func decision(requiredInputs: Set<Modality> = []) -> ModelRequirement { ... }

    var allowsLocal: Bool { kinds.contains(.chat) }
    func models(_ lists: [ModelKind: [ModelDescriptor]], kind: ModelKind) -> [ModelDescriptor]  // filter by requiredInputs
}
extension ModelStore { func listed(for requirement: ModelRequirement, kind: ModelKind? = nil) -> [ModelDescriptor] }
```

`requiredInputs` filtering uses `descriptor.inputModalities` when set; when nil it falls back to the existing
`capabilities.contains(.vision)` test for `.image` only (local models have nil modalities), and a nil descriptor never
passes a non-image requirement. Chat list = `ModelStore.models`; other kinds = `listsByKind[kind]`. Replace
`needsVision` everywhere: `DecisionsStore.swift:85` becomes
`.decision(requiredInputs: images.isEmpty ? [] : [.image])`; `:125-126` become
`guard models.models(of: .decision).isEmpty` then `await models.refreshKinds()`. `CloudSignInLogic.swift:34` and
`ExtractSession.swift:61` keep working through `listed(for:)`. Delete `needsVision`, `Kind` and the old two-argument
`models(chat:decision:)`. Also drop the now unused `ModelRequirement.Kind` references.

**Step 10.** Tests (see Test plan) and a final sweep. **Verify**:
`grep -rn "decisionModels\|refreshDecisionModels\|decisionDescriptors\|needsVision\|decisionSource\|decisionLoadFailure" --include=*.swift . | grep -v worktrees`
→ no output. Run `scripts/source-check.sh` and `scripts/native-ratchet.sh` → exit 0. Commit
`refactor(core): list catalog models by kind from one fetch`; push; CI green.

### Phase 3: kind filter in the picker, apps declare requirements

**Step 11.** `ModelPickerSheet`: add `@State private var kind: ModelKind`, initialised to `requirement.kinds[0]`. Only when
`requirement.kinds.count > 1`, show a system segmented `Picker("Kind", selection: $kind)` (each case a `Label` + SF
Symbol; `.pickerStyle(.segmented)`, placed in the existing list or toolbar section using the sheet's current pattern,
no custom chips). `listed` (line 313) becomes `models.listed(for: requirement, kind: kind)`; `cloudFailure`
(316-318) uses `models.loadFailures[.anyrouter]` for `.chat` and `models.kindLoadFailure` otherwise. Add a
`label` string and `systemImage` to a small `ModelKind` extension in `Features/ModelPicker/ModelKindPresentation.swift`
(new; Features may import Engines types as the picker does today). Accessibility identifier `model-picker.kind`.
Single-kind requirements (chat, decision, extract) render exactly as today: the control is absent.

**Step 12.** Declare requirements at the mini apps. Decisions already does (Step 9). Extract
(`ExtractSession.swift:61`) keeps `.chat`. Do not add an app that offers several kinds in this plan; the multi-kind path
is covered by a unit test and a UI test using a stub requirement (below).

**Step 13.** `PLAN.md`: in "What the app does today" replace "`ModelKind` (chat, embedding, rerank, decision) is parsed at the
engine boundary and the chat picker lists chat only" with the new kinds, the single fetch and
"`ModelRequirement` names kinds and required input modalities"; delete any open-work line this plan finishes; add the
follow-ups from Maintenance notes under Open work. Do not add SHAs or status logs (AGENTS.md "Updating PLAN.md").

**Verify**: commit `feat(ui): filter the model picker by kind when a requirement allows several`; push; CI green; then
`gh workflow run verify-ui.yml --ref main -f flows=<picker UI test class>` and read the screenshots (see the
verify-anyrouter-ios skill) to confirm the segmented control appears only in the multi-kind test and passes
`performAccessibilityAudit()`.

## Test plan

Model every new test on `Tests/Engines/AnyRouter/ModelKindTests.swift` (Swift Testing, inline `CatalogSample` JSON, `#expect`).

- **Classifier** (Phase 1): table of sample to kind (image, speech, transcription, omni chat, unknown video output, plus
  the five existing), and "decision beats image output".
- **Grouping** (Phase 2, `ModelKindTests.swift`): one list with every sample gives `descriptors(usable:)` with
  `[.chat].map(\.id)` equal to today's chat ids, `[.decision]` equal to today's decision ids and display names, no key for
  `.other`; modalities are copied onto descriptors. Replace the assertions of `theChatListHoldsOnly...` and
  `ModelListRecoveryTests.swift:24` rather than deleting the intent.
- **One request** (Phase 2): extend `AnyRouterEngineKindTests` with a counting `StubbedAPI` handler (see how
  `Tests/Engines/AnyRouter/AnyRouterEngineTests.swift` counts calls) and assert `modelsByKind()` makes exactly 1 request.
  `availableModels()` still returns only chat ids (existing test `availableModelsSkipsDecisionEmbeddingAndRerankModels`).
- **Contract decode** (Phase 2): `ModelDescriptor` JSON without modality keys decodes with nil fields; with keys, round-trips.
  Unknown modality string (`"hologram"`) decodes. Put it next to the existing descriptor/cache tests (find with
  `grep -rln cloudListKey Tests`).
- **Requirement** (Phase 2): port `Tests/Features/MiniAppModelChoiceTests.swift` to the new API (same expectations: photo
  keeps only image-capable decision models, `allowsLocal` false for decision, chat is every chat model); add "nil
  modalities pass only via the vision fallback" and "multi-kind requirement returns each kind's list".
- **Store** (Phase 2): port `DecisionsStoreTests.swift` lines 87, 137, 151-153, 378 to `models.models(of: .decision)` and
  `.decision(requiredInputs: [.image])`; add: a failed `refreshKinds()` keeps the old lists and sets `kindLoadFailure`;
  `forgetCloudList()` empties `listsByKind`.
- **UI** (Phase 3): one UI test in `UITests/` (copy the structure of the existing model picker UI test; find it with
  `grep -rln "model-picker" UITests`) launching the picker with a two-kind requirement via the demo catalog, asserting
  `model-picker.kind` exists and switching it changes the list; and that the chat picker has no such element.
- Coverage: every new line in Core and logic files is exercised; `scripts/coverage-gate.sh` runs in CI.

## Done criteria

- [ ] CI on `main` is green for the last commit of each phase (`gh run list --workflow CI --branch main -L 1` shows success)
- [ ] `grep -rn "decisionModels\|refreshDecisionModels\|decisionDescriptors\|needsVision" --include=*.swift . | grep -v worktrees` prints nothing
- [ ] `AnyRouterEngine` makes one `GET /models` per refresh (the counting test passes)
- [ ] An image-output sample never appears in `availableModels()` or the chat picker (test passes)
- [ ] `ModelDescriptor` JSON written by the previous build still decodes (test passes)
- [ ] `scripts/source-check.sh` and `scripts/native-ratchet.sh` exit 0; native baseline unchanged or lower
- [ ] No file outside "In scope" modified (`git status`); no reference-app names or secrets in the diff (`gitleaks git .` if installed)
- [ ] `PLAN.md` updated; `plans/README.md` row updated if the file exists
- [ ] Report states that local builds and tests were skipped

## STOP conditions

Stop and report (do not improvise) if:

- Any "Current state" excerpt does not match the live code (drift).
- Step 0 finds the API now exposes an explicit kind/type field and you are unsure how it maps to the enum: report the field
  name and sample values, and propose the mapping before coding.
- A live or recorded catalog entry contradicts an inferred rule (for example a chat model whose output includes `audio`
  alongside text, which Step 1 would classify as `.speech`). Real chat models must never leave the chat picker; report it.
- `ModelDescriptor` cannot gain the two fields without breaking another Codable site (a `CodingKeys` enum, a custom
  `init(from:)`, or SwiftData storage of the struct). Report the file.
- A step's CI run fails twice after a reasonable fix, or fixing it needs an out-of-scope file.
- The coverage gate fails on a line you cannot cover with a pure test.

## Maintenance notes

- A new catalog kind means: one `ModelKind` case, one rule in `classify` with a sample from a live entry, one test. The
  `.other` bucket is the safety valve: an unrecognised entry is hidden, never shown as chat. Review the invented
  samples against live data as soon as image or audio models appear in the public list.
- Reviewer focus: classification order in `classify` (decision first, specific outputs before text), the optional
  decode of the new descriptor fields, and that `availableModels()` stays chat-only for the `ChatEngine` contract.
- `Core/Contract.swift` is the shared contract: lane A reviews the two new optional fields and `Core/Modality.swift`.
- Deliberately not done, to be planned separately (touching the files named):
  1. Image generation app: new `Engines/AnyRouter/ImageEngine.swift` (`POST /images/generations`, check the docs for the route), a feature folder under `Features/`, a `ModelRequirement(kinds: [.image])`.
  2. Cloud text-to-speech and speech-to-text: `Engines/Voice/*` and `Features/Voice/VoiceHub.swift`. Voice has its own `VoiceModelKind` (stt/tts) and catalog; decide there whether cloud `.speech` / `.transcription` entries join that catalog or stay separate.
  3. Embeddings and rerank clients (memory search, Extract ranking): a new engine file plus `ModelRequirement(kinds: [.embedding])`; these never need a picker, a default id in settings is enough.
  4. OCR models: `AnyRouterOCRReader` (`POST /api/v1/ocr/extract`) is a route, not a catalog kind today. A separate `.ocr` case is only worth adding once the catalog lists OCR models.
- If pagination or per-kind endpoints ever appear on `GET /models`, `fetchCatalog()` is the single place to change.
