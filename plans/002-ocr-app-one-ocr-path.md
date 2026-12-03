# Plan 002: Add a Scan Text mini app and route all OCR through one reader

> **Executor instructions**: Follow this plan step by step. Run every
> verification command and confirm the expected result before moving to the
> next step. If anything in the "STOP conditions" section occurs, stop and
> report — do not improvise. When done, update the status row for this plan
> in `plans/README.md` — unless a reviewer dispatched you and told you they
> maintain the index.
>
> **Drift check (run first)**:
> `git diff --stat 47c564b..HEAD -- Features/Attachments Features/Extract Features/Chat Features/Shell Features/Decisions Features/Inbound Shared/InboundChat.swift Tests/Features`
> If any in-scope file changed since this plan was written, compare the
> "Current state" excerpts against the live code before proceeding; on a
> mismatch, treat it as a STOP condition.

## Status

- **Priority**: P2
- **Effort**: L
- **Risk**: MED
- **Depends on**: none hard. Soft: plans/001 (live camera, `CameraCaptureView`) and plans/003 (data-driven Apps list). Neither exists at planning time (`plans/` is empty); Step 0 says what to do either way.
- **Category**: direction
- **Planned at**: commit `47c564b`, 2026-12-03

## Why this matters

Reading text from a photo is a common job, but today it is buried: a submenu of the composer + button that ends in a small sheet. The app also has two on-device OCR paths. `ChatViewModel.readText` and `AttachmentIngest.image` use the old line-by-line `VNRecognizeTextRequest` (drops tables), while Extract and the `ocr_image` tool use `VisionTextReader` (Vision document recognition, keeps tables). The same receipt reads differently depending on the door you walk through. This plan adds a standalone **Scan Text** screen (photo, camera, file, PDF or document scan to editable text, with Copy, Share, Translate, Send to chat), puts every OCR caller on `ImageTextReading`, and adds a "Read Text from Image" Shortcuts action.

## Current state

- `Features/Attachments/ImageTextReading.swift` — `ImageText` (text + tables, `rendered` gives Markdown tables), protocol `ImageTextReading`, and `VisionTextReader`. Its last line is the only intended use of the old path:
  ```swift
  // ImageTextReading.swift:41-54 (shape)
  struct VisionTextReader: ImageTextReading {
      func read(_ image: Data) async throws -> ImageText {
          var request = RecognizeDocumentsRequest()
          ...
          if let document = try? await request.perform(on: image, orientation: nil).first?.document { ... if !read.isEmpty { return read } }
          return ImageText(text: TextExtraction.ocr(image) ?? "")   // :52, the fallback
      }
  }
  ```
- `Features/Attachments/AttachmentIngest.swift` — `enum TextExtraction` at :133. `ocr(_:)` at :156 is `VNRecognizeTextRequest`; `texts(inImages:)` at :149 is its batch form (only caller: ChatViewModel:343). `AttachmentIngest.image(from:filename:store:)` calls `TextExtraction.ocr(jpeg)` at :33. Tests call it at `Tests/Features/AttachmentIngestTests.swift:87,99,101,109` and `TextExtraction.ocr` at :71-72 (keep those two).
- `Features/Attachments/OCRLogic.swift` — `ScannedText`, and `OCRLogic`: `languages(supported:)` (Vision's BCP-47 names for `VNRecognizeTextRequest`, e.g. "vi-VT") and `documentLanguageIndexes(codes:)` (bare codes "vi"/"en" for `RecognizeDocumentsRequest`), `scanPresetIDs = ["translate", "split-bill", "summarize"]`, `noTextMessage`, `join`, `appended`. The two language functions are NOT duplicates: they speak two different Vision APIs and both stay while the fallback exists.
- `Features/Chat/ChatViewModel.swift` — `scannedText` (:336), `readText(from:)` (:339-345, calls `TextExtraction.texts`), `finishReading` (:356-362), `useScan` (:365-372), and inside `start(_ request:...)` at :632: `if !request.readsTextFrom.isEmpty { readText(from: request.readsTextFrom.compactMap { try? Data(contentsOf: $0) }) }`.
- `Features/Chat/ChatScreen.swift:270` — `.sheet(item: $chat.scannedText) { ReadTextSheet(...) }`; `applyInbound()` at :201 calls `chat.start(request, preset:)`.
- `Features/Presets/PresetOptionsSheet.swift:70` — `ReadTextSheet` (only user: ChatScreen:270).
- `Features/Chat/Composer.swift` — `@State readsText` (:20); camera cover (:218-221) and photo loader (:388) branch on it; preset action `.readPhoto` (:300-302) and the quick-send path (:337, `model.readText(from: [data])`); the + menu has a `Menu("Read text") { Photos, Camera }` (:413-421, ids `composer.read-text/-photos/-camera`) and `openExtract()` (:395-399) which calls `shell.presentExtract(seed:)`.
- `Features/Extract/ExtractSession.swift` — `@MainActor @Observable final class ExtractSession`. Source loading is reusable as is: `load(_ seed: ExtractSeed)`, `load(file:)`, `load(images:name:)`, `load(pdf:name:)` (text layer first, else pages rendered by `PDFPageImages`), then private `read` which uses `deviceReader` or, when `usesCloudReader`, `cloudReader(name)` (re-encodes to JPEG, 3000 px, to stay under the 5 MiB cap). Results are `OCRLogic.join(parts)` of `ImageText.rendered`; empty gives `errorMessage = OCRLogic.noTextMessage`. Properties: `text` and `phase` are `private(set)`.
- `Features/Extract/ExtractScreen.swift` — the exemplar screen: `ExtractSheet` wrapper (:5-16), source `Menu` with Photos/Files/Scan (`extract-photos/-files/-scan`, :155-170), `.photosPicker`, `.fileImporter(allowedContentTypes: [.pdf, .image])`, `DocumentScanner` cover, cloud toggle `readerSection` (:200-208, `Toggle(...).formSwitches()`), `.task { session.cloudReader = app.cloudOCR; ... }`, `ShareLink` in the toolbar, `isSignedIn` (`if case .signedIn = app.account.state`). Demo stages: `Features/Extract/ExtractSession+Demo.swift` (`DemoData.isEnabled`, launch arg `-ARDemoExtract`).
- `Features/Extract/DocumentScanner.swift` — VisionKit document camera (`DocumentScanner.isAvailable`, `onScan: ([Data])`, `onFailure: (String)`). `Features/Attachments/AttachmentViews.swift:144` — `CameraPicker` (`UIImagePickerController`, `isAvailable`, `onCapture: (Data)`). Plan 001's `CameraCaptureView` does not exist yet.
- `Features/Shell/ShellModel.swift` — `Route { chat, hub, apps, extract }` (:8), `isExtractPresented` (:17), `extractSeed`, flags reset in `newChat`, `select`, `useTheApp`, `open` (:74, :83, :92, :113), `presentExtract(seed:)` (:131), `start(_ request: InboundChat)` (:141, new chat, closes sheets, sets `inbound`). `Features/Shell/AppShell.swift:23` — `.sheet(isPresented: Bindable(shell).isExtractPresented) { ExtractSheet().presentationSizing(.page) }`.
- `Features/Decisions/AppsScreen.swift` — `enum AppsDestination { runner, extract }` (:5), `AppsSheet` (stack, `openExtract: { path = [.extract] }`), `AppsScreen` with a hand-written Extract row in its own `Section` (id `apps-extract`). Both Apps entry points reach it from the sidebar row `sidebar-apps`.
- `Shared/InboundChat.swift` — `InboundChat { text, presetID, sendNow, asksForText, startsVoice, files, readsTextFrom }`; `Features/Inbound/ShareImportLogic.swift:18` fills `readsTextFrom` from the share extension.
- `Engines/AnyRouter/OCR/AnyRouterOCRReader.swift` — cloud reader, `POST /api/v1/ocr/extract`, 5 MiB cap; reached only through `app.cloudOCR` (`App/AppState.swift:59,184`), never given to tools. Do not change it.
- `Features/Inbound/HeadlessIntents.swift` — Shortcuts intents that run headless and return a string (`struct SummarizeIntent: AppIntent { static let title; static let description; @Parameter ...; init() {}; @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> }`); no `openAppWhenRun`. `Features/Inbound/AskAnyRouterIntent.swift:82` — `AnyRouterShortcuts.appShortcuts` (4 entries; phrases must contain `\(.applicationName)`). No `IntentFile` is used anywhere yet.
- Conventions (AGENTS.md): native first (system `Form`, `Menu`, `ShareLink`, `Label` + SF Symbols, toolbar roles, 44 pt hit areas, no hand-made cards); logic in pure `*Logic.swift` with 100% line coverage (`scripts/coverage-gate.sh` gates `Features/*Logic.swift`, `*Store.swift`, `*Model.swift`; each `?? fallback` counts as a line); Swift file names unique repo-wide; never write the name of the reference app or its publisher anywhere.

## Commands you will need

No local Xcode for agents. CI is the gate.

| Purpose | Command | Expected on success |
|---|---|---|
| Custom-UI ratchet | `scripts/native-ratchet.sh` | exit 0 |
| Source checks (unique names, banned type names, colors) | `scripts/source-check.sh` | exit 0 |
| Secrets | `gitleaks git .` (if installed) | no leaks |
| Push | `git pull --rebase origin main && git push origin HEAD:main` | pushed |
| CI status | `gh run list --workflow CI --branch main -L 1` then `gh run view <id> --log-failed` | conclusion success |
| UI evidence | `gh workflow run verify-ui.yml --ref main -f journeys=none -f flows=ScanTextTests` (see `.claude/skills/verify-anyrouter-ios/SKILL.md`; one run at a time, only when main CI is idle) | run green, `verify-evidence` artifact exists |

Do not run `xcodebuild`, `swift build`, `node`, `bun` or docker. Say plainly in your report that local builds and tests were skipped. Never push red code to main: re-read each edit as a compiler would.

## Suggested executor toolkit

- `ios-design` skill when laying out the screen in Step 4.
- `verify-anyrouter-ios` skill for the UI evidence run in Step 9.

## Scope

**In scope**
- Create: `Features/ScanText/ScanTextLogic.swift`, `Features/ScanText/ScanTextSession.swift`, `Features/ScanText/ScanTextSession+Demo.swift`, `Features/ScanText/ScanTextScreen.swift`, `Features/Inbound/ScanTextIntent.swift`, `Tests/Features/ScanTextLogicTests.swift`, `Tests/Features/ScanTextSessionTests.swift`, `Tests/Features/ScanTextIntentTests.swift`, `UITests/ScanTextTests.swift`
- Modify: `Features/Attachments/AttachmentIngest.swift`, `Features/Attachments/OCRLogic.swift`, `Features/Chat/ChatViewModel.swift`, `Features/Chat/ChatScreen.swift`, `Features/Chat/Composer.swift`, `Features/Presets/PresetOptionsSheet.swift` (delete `ReadTextSheet` only), `Features/Shell/ShellModel.swift`, `Features/Shell/AppShell.swift`, `Features/Decisions/AppsScreen.swift`, `Features/Inbound/AskAnyRouterIntent.swift` (add one shortcut), `Tests/Features/ReadTextTests.swift`, `Tests/Features/ShareHandoffTests.swift`, `Tests/Features/AttachmentIngestTests.swift` (only if a test needs the new reader parameter), `scripts/native-baseline.txt` (via the script), `PLAN.md`

**Out of scope**
- `Engines/AnyRouter/OCR/AnyRouterOCRReader.swift` and the server contract (5 MiB cap stays).
- `Features/Extract/ExtractSession.swift` behavior: do not edit it. Scan Text composes it (see Step 3 and Maintenance).
- `Engines/Tools/OCRImageTool.swift`, `ToolRegistry`: already on `ImageTextReading`.
- `project.yml`, `*.xcodeproj`, entitlements, Info.plist (the camera and photo strings already exist for Extract and the composer).
- A new "OCR" server endpoint, handwriting modes, or language pickers.
- The `InboundChat.readsTextFrom` field itself (keep it; only its consumer moves).

## Git workflow

Trunk-based per AGENTS.md: work on `main` in your own clone or worktree, no pull request. `git pull --rebase origin main` before each push. Commits: `type(scope): subject`, simple English, for example `feat(ui): Scan Text screen`, `refactor(core): read photo text through ImageTextReading`. Each commit ends with the line `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Put `[skip ci]` on commits that only touch PLAN.md. Never force-push. A step may be pushed alone only if it compiles on its own (Steps 1, 2 and 7 do; Steps 3 to 6 should land together in one push so main never has a half-wired screen).

## Steps

### Step 0: Check the soft dependencies

Run `ls plans/` and `grep -rn "CameraCaptureView" Features | head -3`, `grep -n "AppsDestination" Features/Decisions/AppsScreen.swift`.
- If `CameraCaptureView` exists (plan 001 landed): in Step 4 use it instead of `CameraPicker` (same "one photo, `Data`" job), copying how plan 001 wired it in the composer.
- If not: use `CameraPicker`. Say which in your report.
- If plan 003 landed and the Apps list is data-driven (no hand-written `apps-extract` row): in Step 5 register Scan Text the way 003 registers Extract instead of adding a row. If the list is still hand-written, do Step 5 as written.

**Verify**: you can name, in your notes, which of the two cases you are in.

### Step 1: Put attachments on the one reader, drop the batch helper

In `Features/Attachments/AttachmentIngest.swift`:
1. Give `image(from:filename:store:)` a parameter `reader: any ImageTextReading = VisionTextReader()` (last, defaulted so `ChatViewModel:327` and the four test calls compile unchanged). Replace `let ocr = TextExtraction.ocr(jpeg)` with:
   ```swift
   let read = try? await reader.read(jpeg)
   let ocr = read.flatMap { $0.isEmpty ? nil : $0.rendered }
   ```
   (Tables now reach the model as Markdown; a failed read is "no text", as before.)
2. Leave `TextExtraction.texts(inImages:)` for now (its only caller goes in Step 6, where it is deleted). Keep `TextExtraction.ocr`: it is `VisionTextReader`'s fallback and is covered by `AttachmentIngestTests.swift:71`. Update its doc comment to say it is the fallback of `VisionTextReader`, not an entry point.


**Verify**: `grep -n "reader: any ImageTextReading" Features/Attachments/AttachmentIngest.swift` → one match. Push, then CI green (`gh run list --workflow CI --branch main -L 1`).

### Step 2: Scan Text logic (pure, gated at 100%)

Create `Features/ScanText/ScanTextLogic.swift`:
```swift
import Foundation

enum ScanTextError: Error, Equatable, LocalizedError {
    case noText
    var errorDescription: String? { OCRLogic.noTextMessage }
}

enum ScanTextLogic {
    /// The presets the "Send to chat" menu offers after Translate (which has its own button).
    static let sendPresetIDs = ["split-bill", "summarize"]
    static let translatePresetID = "translate"

    static func canUse(_ text: String) -> Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// A new chat with the text in the composer; with a preset its prompt goes in front. Never sent by itself.
    static func chatRequest(text: String, presetID: String?) -> InboundChat {
        InboundChat(text: text.trimmingCharacters(in: .whitespacesAndNewlines), presetID: presetID, sendNow: false)
    }

    /// The photos behind the shared file URLs; a file that cannot be read is skipped.
    static func images(from urls: [URL]) -> [Data] { urls.compactMap { try? Data(contentsOf: $0) } }

    /// The Markdown text of one image read, or `noText`.
    static func recognized(_ read: ImageText) throws -> String {
        guard !read.isEmpty else { throw ScanTextError.noText }
        return read.rendered
    }

    /// One image, shrunk like an attachment, read by `reader`. For the Shortcuts action.
    static func read(_ image: Data, with reader: any ImageTextReading) async throws -> String {
        let shrunk = ImageProcessing.jpeg(from: image, maxSide: 3000)
        return try recognized(try await reader.read(shrunk ?? image))
    }
}
```
Check `InboundChat`'s memberwise init accepts `text:presetID:sendNow:` (`AskAnyRouterIntent.swift` calls it so); the `?? image` is one covered line only if both branches are tested (Step 2 tests below do that).

Create `Tests/Features/ScanTextLogicTests.swift` (Swift Testing; model its structure on `Tests/Features/ReadTextTests.swift`). Cases: `canUse` false for "", spaces and newlines, true for "x"; `chatRequest` trims text, keeps preset id, `sendNow == false`, nil preset; `images(from:)` reads two temp files and skips a missing URL; `recognized` throws `ScanTextError.noText` for `ImageText(text: " ")` and returns Markdown with a table for `ImageText(text: "A", tables: [[["h1","h2"],["1","2"]]])` (assert it contains "| h1 | h2 |"); `read(_:with:)` with a fake reader (copy `FakeReader` from `Tests/Features/ExtractSessionTests.swift:13`) for a real PNG (use the `pngData(width:height:)` helper that ReadTextTests uses) and for bytes that are not an image (hits the `?? image` branch); `ScanTextError.noText.errorDescription == OCRLogic.noTextMessage`.

**Verify**: `scripts/source-check.sh` → exit 0. Push; CI green; coverage gate does not list `ScanTextLogic.swift` below 100%.

### Step 3: ScanTextSession (reuses ExtractSession for sources)

Create `Features/ScanText/ScanTextSession.swift`: `@MainActor @Observable final class ScanTextSession`. It owns a private `ExtractSession` named `source` (created with `ExtractSession(picks: picks)`; take `picks: MiniAppModelPicks = MiniAppModelPicks()` as init parameter like ExtractSession does) and only uses its loading half. Shape:
```swift
var text = ""                      // editable copy, what the person copies and shares
var errorMessage: String?
var sourceName: String? { source.sourceName }
var isReading: Bool { source.phase == .reading }
var usesCloudReader: Bool { get { source.usesCloudReader } set { source.usesCloudReader = newValue } }
var deviceReader: any ImageTextReading { get { source.deviceReader } set { source.deviceReader = newValue } }
var cloudReader: (String?) -> (any ImageTextReading)? { get { source.cloudReader } set { source.cloudReader = newValue } }
var canUse: Bool { ScanTextLogic.canUse(text) }

func load(images: [Data], name: String) async { await source.load(images: images, name: name); adopt() }
func load(file url: URL) async { await source.load(file: url); adopt() }
func load(_ seed: ExtractSeed) async { await source.load(seed); adopt() }
private func adopt() { text = source.text; errorMessage = source.errorMessage }
```
(Add the two `load` overloads for PDF only if the screen needs them; `load(file:)` already handles PDFs.) A new load replaces the edited text, which is the wanted behavior. Create `Features/ScanText/ScanTextSession+Demo.swift` mirroring `ExtractSession+Demo.swift`: `static var demoStage: String?` from launch key `ARDemoScanText` (stages "empty", "text"), and `applyDemo(stage:)` that sets `text = ExtractSession.demoText` for "text".

Create `Tests/Features/ScanTextSessionTests.swift`, modeled on `Tests/Features/ExtractSessionTests.swift` (same `FakeReader`, `pdf(_:)` helper, `testDefaults()`, `MiniAppModelPicks(defaults: testDefaults())`). Cases: images load fills `text` from the device reader and keeps a table as Markdown (fake reader returning `ImageText(text:, tables:)`); no text sets `errorMessage == OCRLogic.noTextMessage`; reader error surfaces in `errorMessage`; a PDF with a text layer is read without OCR (fake reader that fails if called); `usesCloudReader` true with a fake cloud reader uses it, and with `cloudReader` returning nil falls back to device; editing `text` after a load survives until the next load; `canUse` follows `text`.

**Verify**: re-read both files as a compiler would (Swift 6 strict concurrency: session is `@MainActor`; tests are `@MainActor struct`). Do not push yet; continue to Step 6 first.

### Step 4: The screen

Create `Features/ScanText/ScanTextScreen.swift` with `ScanTextSheet` (NavigationStack + `Button(role: .close)`, copy `ExtractSheet`) and `ScanTextScreen` (`@State private var session = ScanTextSession()`; environment `AppState`, `ShellModel`). Native Form, title "Scan Text", inline. Content, top to bottom:
1. **Source** section: `Menu` labelled `Label(session.text.isEmpty ? "Choose a source" : "Choose another", systemImage: "text.viewfinder")`, id `scantext-source`, items Photos (`scantext-photos`), Camera (`scantext-camera`, `.disabled(!CameraPicker.isAvailable)`), Files (`scantext-files`), Scan (`scantext-scan`, `.disabled(!DocumentScanner.isAvailable)`). Wire exactly as ExtractScreen does: `.photosPicker` (max 5, `.images`, load `Data` via `loadTransferable(type: Data.self)`, copy its `loadPhotos`), `.fileImporter(allowedContentTypes: [.pdf, .image])` to `session.load(file:)`, `.fullScreenCover` with `DocumentScanner` to `load(images:name: "Scan")`, and a `.fullScreenCover` with `CameraPicker { data in Task { await session.load(images: [data], name: "Photo") } }.ignoresSafeArea()` (or `CameraCaptureView`, see Step 0). Show `ProgressView("Reading")` while `session.isReading`; otherwise a secondary help text while empty ("A photo, PDF or scan. Its text is read on this device.").
2. **Text** section (header: `session.sourceName ?? "Text"`): `TextField("Recognized text", text: $model.text, axis: .vertical).lineLimit(6...30)`, id `scantext-text`. Tables stay as Markdown rows in this text.
3. Error row if `session.errorMessage` (copy ExtractScreen's red `Label`).
4. **Actions** section, only when `session.canUse`: `Button { UIPasteboard.general.string = session.text; copied += 1 } label: { Label("Copy", systemImage: "doc.on.doc") }` (id `scantext-copy`, add `.sensoryFeedback(.success, trigger: copied)`); `Button { send(preset: ScanTextLogic.translatePresetID) } label: { Label("Translate", systemImage: "character.bubble") }` (id `scantext-translate`); `Menu("Send to chat", systemImage: "bubble.left.and.text.bubble.right")` (id `scantext-send`) with `Button("Just the text") { send(preset: nil) }` and one button per `ScanTextLogic.sendPresetIDs` using `app.presets.preset(id:)` title and symbol (this keeps what the old sheet offered). `send(preset:)` is `shell.start(ScanTextLogic.chatRequest(text: session.text, presetID: preset))` (it closes every sheet and opens a fresh chat with the text in the composer).
5. **Reader** section only when signed in (reuse the `isSignedIn` computed property shape from ExtractScreen): `Toggle("Better quality (sends to AnyRouter)", isOn: $model.usesCloudReader).formSwitches()`, id `scantext-cloud-reader`, footer "Off: the image is read on this device. On: the image is sent to AnyRouter to be read. Applies to the next image you choose."
6. Toolbar: `ShareLink(item: session.text)` at `.topBarTrailing` when `session.canUse`.
7. `.task { session.cloudReader = app.cloudOCR; if let stage = ScanTextSession.demoStage { session.applyDemo(stage: stage) } else { let images = shell.takeScanTextSeed(); if !images.isEmpty { await session.load(images: images, name: "Photo") } } }`

No custom chrome, no `.onTapGesture`, no `RoundedRectangle`, no `ARColor`. Only system text styles.

**Verify**: `scripts/native-ratchet.sh` → exit 0, hits unchanged for new files (they must have zero). `scripts/source-check.sh` → exit 0.

### Step 5: Shell and Apps entry

`Features/Shell/ShellModel.swift`: add `scanText` to `Route`; `var isScanTextPresented = false`; `private(set) var scanTextSeed: [Data] = []`; set `isScanTextPresented = false` next to every `isExtractPresented = false` (`newChat`, `select`, `useTheApp`); in `open(_:closeSidebar:)` add `isScanTextPresented = route == .scanText`; add
```swift
/// Opens Scan Text over the chat, on photos already in hand (may be empty).
func presentScanText(images: [Data]) { scanTextSeed = images; open(.scanText, closeSidebar: true) }
func takeScanTextSeed() -> [Data] { defer { scanTextSeed = [] }; return scanTextSeed }
```
`Features/Shell/AppShell.swift`: next to line 23 add `.sheet(isPresented: Bindable(shell).isScanTextPresented) { ScanTextSheet().presentationSizing(.page) }`.

`Features/Decisions/AppsScreen.swift`: add `scanText` to `AppsDestination`; `AppsSheet` passes `openScanText: { path = [.scanText] }` and its `switch` gets `case .scanText: ScanTextScreen()`; `AppsScreen` gets `var openScanText: () -> Void` and a second row in the same `Section` as Extract, copied from the Extract row: title "Scan Text", subtitle "Read the text in a photo, PDF or scan", symbol `text.viewfinder`, id `apps-scan-text`. Update every `AppsScreen(...)` call site (`grep -rn "AppsScreen(" Features UITests Tests`).

**Verify**: `grep -rn "isScanTextPresented" Features | wc -l` → at least 6 (declaration, 3 resets, open, sheet).

### Step 6: Move every old "read text" caller to the screen, delete the old sheet

1. `Features/Chat/Composer.swift`: delete `@State readsText` and every branch on it. Camera cover (:218-221) keeps only `attachImages`; photo loader (:388) keeps only `attachImages`; `.askPhoto` no longer sets it; the `.readPhoto` case (:300) becomes `shell.presentScanText(images: [])`; the quick-send line at :337 becomes `if preset.action == .readPhoto { shell.presentScanText(images: [data]) } else { ... }`. Replace the whole `Menu("Read text") { ... }` (and its `// Reads the text on the device...` comment) with `Button("Read text", systemImage: "text.viewfinder") { shell.presentScanText(images: []) }.accessibilityIdentifier("composer.read-text")` (keeps the id the menu had). Also update the + menu doc comment ("Read text" opens Scan Text).
2. `Features/Chat/ChatViewModel.swift`: delete `scannedText`, `readText(from:)`, `finishReading`, `useScan`, and the `readsTextFrom` line in `start` (:632). Keep `finishIngesting` and `ingestTasks` (attachments use them). Do not touch `fill(_:)` if other code uses it.
3. `Features/Chat/ChatScreen.swift`: delete the `.sheet(item: $chat.scannedText)` block (:270-274). In `applyInbound()` after `chat.start(...)` add `if !request.readsTextFrom.isEmpty { shell.presentScanText(images: ScanTextLogic.images(from: request.readsTextFrom)) }`.
4. `Features/Presets/PresetOptionsSheet.swift`: delete `ReadTextSheet` (its doc comment and struct, from :68 to the end of the struct).
5. `Features/Attachments/OCRLogic.swift`: delete `ScannedText`, `appended(_:to:)` and `scanPresetIDs`. Keep `languages`, `documentLanguageIndexes`, `join`, `noTextMessage`. In `AttachmentIngest.swift` delete `TextExtraction.texts(inImages:)` (Step 1, item 2).
6. Tests: in `Tests/Features/ReadTextTests.swift` delete the tests of the removed API (`appended`, the scan preset list at :50, `onlyPhotosWithTextCount`, and the chat-level `readingAPhoto...`, `aPhotoWithoutTextSaysSo`, `noPhotosDoNothing`, `aScanGoesIntoTheComposer...` tests, plus the `chat()` helper if unused). Keep the language, fixture-read and join tests; change `theReceiptPhotoIsRead` to read the receipt fixture through `VisionTextReader().read(...)` and assert `.rendered` contains "TOTAL" and "80,000" (keep one assertion on `TextExtraction.ocr` so the fallback stays covered). In `Tests/Features/ShareHandoffTests.swift` (:206-215) replace the `vm.scannedText` assertions: the share hand-off now only fills `request.readsTextFrom` (already asserted at :160); the URL-to-photos step is covered by `ScanTextLogicTests`. Add to `Tests/Features/` a `ShellModel` test (find the existing ShellModel test file with `grep -ln "ShellModel" Tests/Features` and append there): `presentScanText(images:)` sets `isScanTextPresented`, `takeScanTextSeed()` returns the images once then empty, and `newChat(closeSidebar:)` / `useTheApp()` close it.

**Verify** (each must print nothing):
- `grep -rn "scannedText\|ScannedText\|ReadTextSheet\|texts(inImages\|useScan\|readsText\b" Features Tests UITests`
- `grep -rn "TextExtraction.ocr" Features` → only `ImageTextReading.swift` (one line) and the definition in `AttachmentIngest.swift`.
Then `scripts/source-check.sh` and `scripts/native-ratchet.sh` → exit 0. Push Steps 3 to 6 together; CI green (iterate on `gh run view <id> --log-failed` as a new commit if red; red main is your first job).

### Step 7: The Shortcuts action

Create `Features/Inbound/ScanTextIntent.swift` following `SummarizeIntent` in `HeadlessIntents.swift`:
```swift
import AppIntents
import UniformTypeIdentifiers

/// Reads the text (and tables) in an image on this device and answers with it. Nothing leaves the device.
struct ScanTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Text from Image"
    static let description = IntentDescription("Read the text in a photo or screenshot, on this device, and get it back as text.")

    @Parameter(title: "Image", supportedContentTypes: [.image])
    var image: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Read text from \(\.$image)") }

    init() {}
    init(image: IntentFile) { self.image = image }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await ScanTextLogic.read(image.data, with: VisionTextReader()))
    }
}
```
It is not `openAppWhenRun` and never uses the cloud reader. If `perform` needs `@MainActor` to satisfy Swift 6 (the existing intents have it), add it. In `Features/Inbound/AskAnyRouterIntent.swift` append to `appShortcuts`: `AppShortcut(intent: ScanTextIntent(), phrases: ["Read text with \(.applicationName)"], shortTitle: "Read text from image", systemImageName: "text.viewfinder")`.

Create `Tests/Features/ScanTextIntentTests.swift` (pattern: `Tests/Features/HeadlessIntentTests.swift`): build `IntentFile(data:filename:type:)` from the receipt fixture (copy the `receiptFixture()` helper and bundle anchor from `ReadTextTests.swift`), call `ScanTextIntent(image:).perform()`, expect `result.value` contains "TOTAL"; for a blank PNG expect it throws `ScanTextError.noText`. Vision can be slow on CI: no polling, just await.

**Verify**: `scripts/source-check.sh` → exit 0 (file names unique). Push; CI green.

### Step 8: UI test

Create `UITests/ScanTextTests.swift` modeled on `UITests/ExtractTests.swift` (launch args `-ARDemoData YES` plus `-ARDemoScanText <stage>`; + menu via `app.buttons["Add"]`; Apps list via `sidebar-apps` and `app.revealSidebar(whenVisible:)`). Tests: (a) + menu "composer.read-text" opens a nav bar "Scan Text" with `scantext-source` present and no Copy button; (b) Apps list shows `apps-scan-text` and it opens the same screen; (c) stage "text": `scantext-text` has the demo text, `scantext-copy`, `scantext-translate` and `scantext-send` exist; tapping Translate lands on the chat with the composer non-empty; (d) `try app.performAccessibilityAudit(...)` on the stage-"text" screen, copying the call and issue filter from `UITests/Flows/AccessibilityAuditTests.swift:41`.

**Verify**: push, then once main CI is idle run `gh workflow run verify-ui.yml --ref main -f journeys=none -f flows=ScanTextTests,ExtractTests`; `gh run watch <id> --interval 120 --exit-status` → success and the `verify-evidence` artifact exists. ExtractTests must still pass (it shares the Apps list).

### Step 9: Docs and baseline

- `scripts/native-ratchet.sh`; if it prints the "fewer hits" notice (Composer or others dropped), run `scripts/native-ratchet.sh --update` and commit `scripts/native-baseline.txt`.
- `PLAN.md`: in the **Apps (D29)** paragraph (line ~174) add Scan Text (sources, editable text with tables, Copy/Share/Translate/Send to chat, opt-in cloud reader) and its entries (Apps list row, composer "Read text", the "Read Text from Image" Shortcuts action); add one Decisions row with the next free D number: "Every on-device OCR goes through `ImageTextReading` (document recognition keeps tables); `TextExtraction.ocr` is only its fallback." Do not add status logs or SHAs. If PLAN.md § Open work lists a task for this, delete that line. Commit with `[skip ci]`.
- Update `plans/README.md` status row if it exists.

## Test plan

- New: `ScanTextLogicTests` (pure logic, fake reader), `ScanTextSessionTests` (loading, tables, errors, PDF text layer, cloud/device choice, edit survives), `ScanTextIntentTests` (real Vision on the receipt fixture, no-text error), a `ShellModel` case for the seed, `UITests/ScanTextTests`.
- Changed: `ReadTextTests` (old chat-level scan tests removed, receipt read through `VisionTextReader`), `ShareHandoffTests` (no `scannedText`).
- Structural patterns: `Tests/Features/ExtractSessionTests.swift` (sessions), `Tests/Features/HeadlessIntentTests.swift` (intents), `UITests/ExtractTests.swift` (UI).
- Verification is CI only: the `main` build for the final commit is green, the coverage gate passes, and the verify-ui run in Step 8 is green.

## Done criteria

ALL must hold:

- [ ] `scripts/source-check.sh` and `scripts/native-ratchet.sh` exit 0 locally
- [ ] `grep -rn "scannedText\|ScannedText\|ReadTextSheet\|texts(inImages\|useScan" Features Tests UITests` returns nothing
- [ ] `grep -rn "TextExtraction.ocr" Features` shows only `ImageTextReading.swift` and the definition
- [ ] `grep -rn "VNRecognizeTextRequest" Features` shows only `AttachmentIngest.swift` (the fallback)
- [ ] The latest `main` CI run is green, including the 100% gate on `ScanTextLogic.swift`
- [ ] The Step 8 verify-ui run is green with its evidence artifact
- [ ] `git status` shows no file outside the Scope list changed
- [ ] `PLAN.md` updated; `plans/README.md` status row updated
- [ ] Report says plainly that no local build or test was run

## STOP conditions

Stop and report (do not improvise) if:

- Any "Current state" excerpt does not match the live code (drift).
- `InboundChat` has no memberwise init taking `text:presetID:sendNow:`, or `ShellModel.start(_:)` no longer closes the sheets and opens a fresh chat.
- `IntentFile` / `supportedContentTypes:` does not compile under the project's Swift 6 settings (read the CI log; do not downgrade the parameter to `Data` or a path).
- `scripts/source-check.sh` reports a duplicate file name or a banned type name you cannot fix by renaming your own new type.
- A step's CI verification fails twice after a reasonable fix attempt.
- Doing the plan seems to require editing `ExtractSession.swift`, `AnyRouterOCRReader.swift`, `project.yml` or another out-of-scope file.
- `VisionTextReader` in `AttachmentIngest.image` makes an existing attachment test time out on CI (do not catch it with a longer timeout; report, since the fix is a design choice).
- The word for the reference app or its publisher would have to appear in any file.

## Maintenance notes

- Scan Text owns an `ExtractSession` only to reuse its source loading (photo, file, PDF with text layer, rendered scan pages, cloud or device reader). That couples two mini apps through an object that also carries fields and a model. If a third consumer appears, move `load*/read` out of `ExtractSession` into a small shared loader instead of adding another wrapper. Deferred here to keep `ExtractSession` and its tests untouched.
- The cloud toggle applies to the next image chosen, as in Extract. Re-reading the current image when it flips was left out on purpose.
- `OCRLogic.languages` and `documentLanguageIndexes` stay as two functions because Vision's two APIs name languages differently. They can merge only when the `VNRecognizeTextRequest` fallback goes away (that needs a later OS floor or a device test showing document recognition never returns empty on a plain photo).
- Attachments now store `ImageText.rendered` (tables as Markdown) in `extractedText`. Existing stored attachments keep their old text. A reviewer should check `AttachmentLogic.capped` still cuts long table output sensibly.
- Reviewers should scrutinize: Composer edits (large file, several `readsText` branches), that the share extension hand-off still ends on the Scan Text sheet, and that Scan Text never sends an image to AnyRouter unless the toggle is on.
- Follow-ups not in this plan: handwriting and language hints, saving scans as chat attachments, an on-device translate (Translate here sends to the chat model), and moving to plan 001's camera once it lands if Step 0 found it missing.
