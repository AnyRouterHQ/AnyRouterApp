# PLAN.md: AnyRouter for iPhone and iPad

This file holds the latest state only. When a task is done, delete its line and update the current state. History lives in git.

## Goal

A native SwiftUI app **AnyRouter** for iPhone and iPad. It follows a reference mobile chat UI and UX (own AnyRouter branding) and chats with:

1. **Apple Foundation Models**, on device
2. **Local Hugging Face models**, GGUF (llama.cpp) and MLX, from a configurable catalog
3. **AnyRouter models**, after **Sign in with AnyRouter** (Clerk native sign-in, then a key minted for this device)

Milestone 1 is a TestFlight internal build on the operator's own iPhone and iPad. A `v0.1.x` tag uploads it (D36). The archive still needs the App Group on the App IDs (E1).

## Decisions

| # | Decision |
|---|---|
| D1 | Native SwiftUI, not the Tauri fork. The look follows the reference design, written natively. |
| D2 | Public repo `AnyRouterHQ/AnyRouterApp`, Apache-2.0. Public also gives free macOS CI minutes. |
| D3 | GGUF (llama.cpp) and MLX both sit behind one `ChatEngine` protocol. |
| D4 | Milestone 1 is a TestFlight internal build with automatic signing and an App Store Connect API key. The four secrets and the app record are in place. Uploads follow D36. |
| D5 | iOS and iPadOS 26.0 minimum, one universal target. FoundationModels needs 26. |
| D6 | Bundle id `oneni.anyr.app`, display name `AnyRouter`. The family is `oneni.anyr.*`. |
| D7 | XcodeGen `project.yml`, no committed `.xcodeproj`. Parallel work adds files without pbxproj conflicts. |
| D8 | CI on GitHub Actions macOS runners is the only build. The operator Mac has no Xcode and a no-local-build rule. |
| D9 | Clerk native sign-in replaces browser OAuth (owner, 2026-12-03). The app uses ClerkKit and ClerkKitUI 1.8.0 (exact pin) with the production key (`CLERK_PUBLISHABLE_KEY`, every configuration). Sign in presents ClerkKitUI's `AuthView` from the topmost screen. A Clerk session, from the sheet or already on the device, mints this device's `sk-ar-` key: `POST /api/v1/keys` with the session token as Bearer, named "AnyRouter for iOS (<device>)", expiring in 90 days. The Keychain keeps the key and its hash, and inference uses only the key. Sign-out revokes the key (`DELETE /api/v1/keys/<hash>`), then signs out of Clerk, and finishes on the device if the revoke fails. A 401, or an expired key at launch, mints the next key silently while a session exists. Free-plan and blocked-account refusals show the server text, with no retry. The app claims `webcredentials:clerk.anyrouter.dev`. The ad-hoc IPA drops that claim. Account deletion stays the anyrouter.dev link, and purchase links stay US-only (D37). `OAuthClient`, `LoopbackCallback` and `PKCE` stay until a phone sign-in is confirmed (CK1). | Native sign-in, passkeys and Sign in with Apple, with no browser hop. |
| D10 | SwiftData for threads and messages, Keychain for the AnyRouter key, `UserDefaults` (through `AppSettings`) for settings. |
| D11 | `Config/Base.xcconfig` is committed, `Config/Local.xcconfig` (Team ID) is gitignored, CI secrets sign. No personal values in git. |
| D12 | UI-facing service protocols live in `Features/Services/`: `AccountService` (adapter over `AnyRouterAuth`) and `ModelHubService` (adapter `LocalModelHub` over `CatalogService` and `ModelDownloadManager`). The UI imports engine types only inside the adapters. |
| D13 | Markdown uses `swift-markdown-ui` (MarkdownUI 2.4.x), themed to our colors. |
| D14 | No custom llama.cpp fork. GGUF features that need more than `libllama` (speculative decoding, TurboQuant KV) wait for an xcframework that builds `common/`. A fork is considered only if a measured on-device need remains after that. |
| D15 | UI boundary: native SwiftUI containers and behavior (split view, sheets with detents, List, Form, toolbars, Liquid Glass on the control layer, Dynamic Type, hardware keyboard) skinned with the reference tokens (colors, radii 10/14/24, spacing, markdown look). Content surfaces stay flat; glass is for navigation and controls only. Type uses text styles, never fixed sizes. |
| D16 | Chat stays one `ChatEngine`. Images, video frames and audio ride on `ChatMessage` attachments and parts. Image generation, speech to text and text to speech are separate protocols behind the same registry, so `ChatDelta` stays text-shaped. |
| D17 | Voice is two seams, `SpeechToText` and `TextToSpeech`. The System engine (`SpeechTranscriber`, `AVSpeechSynthesizer`) is always there. Downloaded engines (WhisperKit STT, TTSKit Qwen3-TTS) run only when installed, selected and the language is on their list; any other language uses the System engine. Moonshine stays Later. |
| D18 | llama.cpp is pinned to tag b12811 through `Packages/LlamaBinary`: a binaryTarget on our own xcframework (release `llama-b12811` of this repo, built by `llama-xcframework.yml`, iOS device and Simulator slices, Metal, `libllama` and `libmtmd`). Upstream ships device slices only, and CI runs on the Simulator. The looped-core 26B files need b12611 or later. To move the pin, run the workflow with a new tag and paste its URL and checksum. |
| D19 | iPhone keeps a wide sidebar drawer (82% of the screen, cap 360 pt) that the chat slides away from, with drag and edge swipe. Operator request; it deviates from the system split view on iPhone only. |
| D20 | Settings is a sheet with a `NavigationStack` and grouped list. Pages plug in through `SettingsDestination`: add a case, title and icon, a branch in `SettingsDestinationView`, and the page as its own file under `Features/Settings/Pages/`. |
| D21 | iPad uses `NavigationSplitView` with automatic column visibility. A compact-width iPad window takes the iPhone drawer path. Chat column, empty state and composer share `readableWidth()` (720 pt cap). The model picker is a popover on iPad and a sheet on iPhone. Settings and small sheets use `.presentationSizing(.form)`. |
| D22 | The Mac app is the iOS app "Designed for iPad", not Mac Catalyst. `llama.xcframework` has only iOS slices, and Catalyst would cut local models behind `#if`. Settings stays the Cmd-comma sheet. |
| D23 | Above the composer: in a chat, one row of capsule glass chips (at most 4 presets, then a More menu with all presets and "Edit Presets"); copy and paste offers and follow-ups are chips. On an empty chat, a short plain list instead (at most 3 rows of symbol, title and secondary detail, then a More row), and under it, set off by system padding, a Chat / Task segmented switch with a one-line caption saying what the mode does (`ChatModeLogic`); Task is agent mode, the chat's Tools switch (operator, 2026-12-03; replaces the two-line starter cards). `ComposerSuggestionLogic` is the only place that decides what shows. Every chip shares one symbol box and one minimum label height, so the row is level. The chat's bottom scroll edge is soft, so no line runs above the chips. On an empty chat the starters follow the Chat/Task switch: Task, on a model with tools, lists the presets marked `"task": true` (research a topic, compare products, plan a trip); the person's own presets lead in both. |
| D24 | Tools reach every model source through one registry (`ToolRegistry.makeHost`), one host (`AgentToolHost`) and one run path (`ToolRunScope`). The llama.cpp and MLX models write the tool text in the family's own format (Qwen, Llama 3, Gemma) and read the calls back themselves (`LocalToolText`), and the `Agent` runs them, at most 4 rounds. It is off until Settings > Integrations > "Tools on this device's models" is on. Apple and local models get 4 tools (clock, calculator, search, page reader first). |
| D25 | An assistant turn is a list of `ReplyPart`s (reasoning, tool steps, subagent, text, file, image, compaction marker), one view per kind. See Reply parts. |
| D26 | Markdown renderer bakeoff. **Proposed: keep MarkdownUI. Waiting for the operator; nothing merged.** The control wins on stream CPU, ties on scroll, and Textual only saves 13 MB, so the numbers make no case to switch. Same base main f42ce94, VStack list, Simulator Release, 3 runs each, mean (spread). Control MarkdownUI + in-place selection (perf 46150718328): stream CPU 24.9 s (13%), long-thread scroll 42.0 s, short 3.7 s, long minus short 38.3 s, peak 147 MB. Textual, bake/textual c9cf7c6 (46138181499): stream CPU 32.3 s (39%, too noisy to rank), long minus short 39.7 s, 134 MB. SwiftStreamingMarkdown, bake/renderer c841ce8 (46145383179): stream CPU 32.7 s (6%), long minus short 47.3 s, 167 MB. If the operator switches for other reasons, pick Textual. It scrolls like the control and uses 13 MB less memory. SwiftStreamingMarkdown is worse on all three: +31% stream CPU, +23% scroll, +20 MB. Neither beats the control on CPU. Before any merge, rerun Textual's stream CPU until its spread is under 15%. Keep MarkdownUI if Textual's stream CPU is more than 15% above the control. Check both branches' screenshots, which are still running. | One renderer for every reply, picked on numbers from one base. |
| D27 | The conversation uses one `TraceRow` (symbol, one line, status, chevron) for reasoning, the tool chain, subagents and compaction. Failed and denied calls stay visible, approvals wait inline with Allow and Deny, a sent question settles at the top and the reply grows below it. See Reply parts. |
| D28 | One app agent for every model source (design in `docs/research/agent-design.md`): memory, one `PromptAssembler` with a token budget per engine, a resumable run state machine, one app loop (`Agent`, Apple keeps its framework loop), bundled and user skills, subagents (unit S1, built), and the live eval set (unit L1, open). Defaults until the operator says otherwise: on-device memories do not reach cloud models unless the user turns that on; the agent saves memories without asking, with a "Memory updated" row and Undo; recall is lexical first, with on-device embeddings only for strong meaning-only hits. |
| D29 | Decisions and Extract are native apps. Each app and its agent tool share one service. See Apps. |
| D30 | Chat titles: the first reply asks for a 2 to 6 word title, on Apple on-device when ready, else the chat's own model, never a cloud model for a device chat. A user-set title is never replaced. |
| D31 | A failed reply stays in the chat with its failure stored on it (`MessageRecord.failureData`, one of twelve `ReplyFailure` kinds plus the raw text). It shows one plain sentence on a failed `TraceRow`, the raw text with Copy, and one action (Retry, Sign in, Choose another model, Shorten chat, Open Local Models). `ReplyFailureLogic` classifies engine errors once. The composer banner is only for what happens before a send. |
| D33 | The fit estimate blocks no local model (0682e61, d8ce14a). It ranks and labels ("May not load on this iPhone"), the engine always lets llama.cpp try, and Settings › Diagnostics names the rule behind each doubt (d32eb0c). The operator ran Inkling 2 Mini on a phone the estimate called too small. | The phone is the evidence; the estimate is a guess. 2026-11-28, lane C. |
| D34 | Apple Intelligence on Private Cloud Compute is a second model of the Apple engine ("apple/pcc", 2b21b67). Its code compiles only with the iOS 27 SDK (`APPLE_PCC_SDK`). The `ios27-build` workflow compiles it. CI and the Device IPA stay on Xcode 26. TestFlight archives with Xcode 27, because ITMS-90725 requires the iOS 27 SDK for uploads from April 2027. The deployment target stays 26.0. The entitlement is behind `AR_PCC_ENTITLEMENT`, off by default (2678cc7). TestFlight already uses that SDK. The Device IPA moves when the operator has `com.apple.developer.private-cloud-compute` on the account and the App ID (docs/testflight.md §5). Until then the row says "Needs iOS 27". For memories PCC is cloud (manager, 2026-11-28): device-only memories never reach it unless the user turns on device memories in cloud chats, because "this device" means this device (`MemoryProfileLogic.isCloud`). | The iOS 27 SDK changes linked-on-or-after behaviour. The upload uses it anyway, because App Store Connect requires it from April 2027. The deployment target stays 26.0. 2026-11-30. |
| D35 | Agent v2 and the Swift core SDK follow `docs/research/agent-v2.md`: option B, our own AI-SDK-shaped protocol in `Core/Agent/` (ModelProvider, ChatModel, ModelPart, Agent with StopCondition, StepPreparing and middleware), Apple models behind `#available` adapters. Middleware has no protocol until its first user: lane B's U16 cloud cache adds `ModelMiddleware`, shaped by that use (manager, 2026-11-29). K3b keeps a GGUF context per loaded model and renders each past reply as the model wrote it: decoded/prompt on turns 2-3 is 0.09/0.08 on Llama 3.2 1B (dense) and 0.11/0.10 on Qwen 3.5 0.8B (hybrid, the default), output equal to a cold run, no extra memory. Known gap: LFM 3 still re-reads every turn (1.00; its reply opens with `<think></think>`), fixed in K3b3. Phase 0 units (U1 to U10) first, then K1 to K5. Each SDK phase moves its callers and deletes the old path; no lasting adapters. Each unit ends in its named check. Operator: PCC yes (D34), local grammar U25 off until LA11 shows a gain; Q1 (iOS 27 floor) and Q3 (AnyRouter embeddings for memories) open, so nothing depends on them. U5b (lane C, K1b): a reply's run is kept as the rounds its last request sent plus the answer (`MessageRecord.sentRounds`), and the next turn on the same model sends them again as message parts, each engine in its own format. A reply from another model, from Apple's engine, or saved before U5b keeps its tool digest. A forced last local round's "Answer now without tools." tail is not sent again, so the turn after it re-reads from that round's results. The probe does not cover tool_choice on the forced round, the local chat template and photos past the engine seam, Apple's engine, notes recitation from round 3, or compaction, which only unit tests cover. U14 (lane C, K3c): an MLX model keeps one `ChatSession`, the latest (model, thread) pair, beside its resident weights, so an unload, a memory warning, another model and a new download drop it. A turn goes on in it only when its history is exactly what the session read (same system text, no edit, deletion or compaction); otherwise it starts fresh. `ModelRequest.sessionID` (U16's field) is the thread id, set on every request of a chat by its `CloudCacheMiddleware`; titles, summaries, compaction and Shortcuts send none. `Usage.decoded` is the prompt tokens run this turn. U15 (lane C, K4): an on-device Apple chat keeps one `LanguageModelSession` (the latest chat's, in an actor held by `AppleFoundationEngine`) and the composer's focus prewarms it (`ChatModel.prewarm(chat:)`, once per chat until a reply). A turn goes on in it, sending the question alone, only when the key (chat, instructions digest, tool specs) matches and the history is exactly what the session read plus its own answer; an edit, deletion, compaction, regenerate, a request with no `sessionID`, a failed, stopped or tool-using turn, and Private Cloud Compute all start new. Tools reach a kept session through `AppleToolRoute`, rebound each turn. Whether reuse stays is the device A/B in `AppleSessionDeviceTests`; `AppleFoundationEngine.reusesSessions` is its one switch. `tokenCount(for:)` is not used yet. | One loop, one contract and one place per cache, instead of four engines that each own theirs. 2026-11-28, manager. |
| D36 | TestFlight uploads from a `v0.1.*` tag only. release-please opens `chore(main): release 0.1.x` when `feat` or `fix` lands on main, and `always-bump-patch` keeps every bump on 0.1. An agent squash-merges that pull request when `scripts/release-ready.py` prints READY. Otherwise it stays open. The merge tags, and the tag uploads. The GitHub release for the tag gets the changelog, the build, the TestFlight status, and the links. A green CI run on main does not upload. History before `39f73d9` is not released. |
| D37 | App Store review rules (2026-12-02, operator). No purchase link for credits in the app: "Get credits" is gone and an out-of-credits row has no fix until an in-app purchase top-up exists. The dashboard link shows on the US storefront only (`StorefrontLogic`). Delete Account is a row on the Settings account card and opens the delete section on anyrouter.dev (`DELETE /api/v1/me` takes a web session only). The first send to a cloud model asks once (`CloudConsentLogic`, 5.1.2(i)); Settings › Privacy holds the answer. The production catalog has no model with its safety training removed; those stay in `dev-models.json`. The App Store version stays on `0.1.x`, never 1.0. Store text lives in `AppStore/` and `app-store.yml` writes it to App Store Connect without submitting. | Fast approval with minimal re-review risk. |
| D38 | Artifacts is one list (operator, 2026-12-03). Data: one `ArtifactListItem` per artifact with an `Origin` of `local(UUID)`, `remote(id)` or `both(local, remote)`, plus title, kind (nil for a kind the app cannot name), updated date and visibility (nil until published). One pure function, `ArtifactListLogic.items(local:remote:)`, builds the rows from the SwiftData records and the published list: a device artifact that carries an AnyRouter id is one row (device title and files, AnyRouter's visibility, the later date), and the published list adds only rows no device artifact claims. Newest first. Published artifacts are not saved on the device: `ArtifactsClient` reads `GET /api/v1/artifacts` (`limit` 100, `cursor` until `next_cursor` is null, at most 10 pages) each time the screen opens or is pulled. The item shape is not in the docs or the OpenAPI file, so it is read from what the endpoint returns to the `anyr` tool, decode-safe. Screen: a sheet from a sidebar row under Apps, a stock `List` with two sections ("On this device", "On AnyRouter") in place of a source filter, `.searchable` on the title, a kind symbol, "Kind · Visibility · relative date" as text, swipe Delete (or Remove for a published one, which keeps its page) and Share Link for unlisted and public only. Signed out, the AnyRouter section is one sign-in row; offline or failed it is one row saying so; the device section always works. Viewer: pushed in the sheet. A page or SVG draws in a `WKWebView` that reads only the artifact's folder, with a rule list and a navigation check that block the web and a store that keeps nothing, because the file is model-written. Markdown kinds use the chat's Markdown view. Other kinds show their source. An artifact that is only on AnyRouter shows kind, visibility and date with "Open on AnyRouter". |
| D39 | Paper app (operator, 2026-12-03: "live camera pointing to document auto highlight things, border ... auto capture and extract, support paper with latex or markdown ... capture to draw and rerender the paper"). Reading: one mini app, Paper. The camera is pointed at a page, the page edge is outlined live, the photo is taken when the page is steady, the page is read into Markdown with LaTeX, and it is drawn again as a clean page to read, edit, copy, share or send to a chat. Capture is the app's shared camera in a page mode that only Paper turns on: Vision finds the page in the feed (`VNDetectDocumentSegmentationRequest`), its border is drawn over the preview, and after one second at rest (`CameraLogic.steadiness`) the photo is taken and handed to the reader. The system document camera (`DocumentScanner`) stays in the source menu for several pages and straightened pages. Text and formulas inside the page are not outlined live, which "highlight things" may also mean (open work). Reading is done by any model that reads images (a `ModelRequirement` for image input, cloud or on device) under one fixed prompt (`PaperLogic.prompt`), or by Vision on the device, which keeps text and tables but not formulas. A cloud model gets a page only after the one-time cloud consent (D37), and the screen says where the page goes before one is read. Rendering is MarkdownUI (D13) with formulas typeset by SwiftMath 1.8.0 (MIT, Core Text, a new package in `project.yml`). `PaperMathLogic` turns `$...$` and `$$...$$` into image links that the page's image providers draw, and any other image is never loaded. A formula SwiftMath cannot parse shows as its LaTeX source. KaTeX in a web view was the other choice. The two were compared from their documentation and source, not built side by side: KaTeX covers more LaTeX and sets a formula in a line exactly on the baseline, but it needs a web view, a bundled script, style sheet and fonts, a second Markdown renderer in JavaScript, and extra work to follow Dynamic Type, dark mode and the accessibility audit. SwiftMath draws at the page's own text size and color, runs no script, and the same providers can later draw formulas in chat replies. Its cost is 7.4 MB of math fonts (twelve families, one used). `PaperFormulaTests` runs it in CI as the proof that it typesets. Scan Text (plan 002) is not a second app: reading on the device is Paper's device reader, so the composer's "Read text" opens Paper on that reader. | One scan flow with two readers, not two apps that differ by one switch. Native rendering keeps one Markdown look and no web content. |
| D32 | The chat's message list is a `VStack`, not a `LazyVStack` (c3e4ac4). The lazy stack placed rows it had not laid out at estimated heights: on a short chat the estimates never settled, so after a swipe the main thread laid the list out without end (perf 46116623560: a core busy 30 s with no query), and on a long chat `scrollTo("bottom")` landed short of the end (bisect 46129022686, all three devices). Cost, Simulator Release, 200 messages (perf 46127733286): launch to responsive 8.6 s -> 12.5 s. M2 now lays out every row, so M2 numbers from before c3e4ac4 do not compare with later ones. If long chats need laziness back, `List` is the next candidate, judged by ShortChatTests and ScrollEndTests. | A hang and a broken jump arrow cost more than a slower open of very long chats. 2026-11-28, lane A. |

MiniCPM 5 2B Q4_K_M is in `models.json` (manager, 2026-11-28) after model-smoke 46133774784: answer "4", load + first token 93.89 s, 0.9 tok/s on the Simulator CPU, 1.5 GB. The 1B Q4_K_M stays in `dev-models.json` only: it loaded on b12811 but answered "2" to "What is 2+2?" (46135283474). No more smoke runs on the 1B until a new GGUF or llama.cpp version.

## Contract (Core/)

Change it only by a reviewed change to `Core/`; do not fork the types. The base shape:

```swift
enum ModelSource: String, Codable, Sendable { case apple, gguf, mlx, anyrouter }

struct ModelDescriptor: Identifiable, Hashable, Codable, Sendable {
  var id: String            // "apple/foundation", "gguf/<hf-repo>/<file>", "mlx/<hf-repo>", "anyrouter/<provider/model>"
  var source: ModelSource
  var displayName: String
  var contextLength: Int?
  var capabilities: ModelCapabilities  // chat, vision, tools, reasoning, plus server tags kept as strings
  var sizeBytes: Int64?           // local models
  var isInstalled: Bool           // remote and apple: true when usable
}

struct ModelMessage: Identifiable, Hashable, Codable, Sendable {
  enum Role: String, Codable, Sendable { case system, user, assistant }
  enum Part { case text(String), attachment(ChatAttachment), toolCall(ToolCall), toolResult(ToolResult) }
  var id: UUID
  var role: Role
  var parts: [Part]
  var createdAt: Date
}

struct GenerationParams: Codable, Sendable {
  var temperature: Double = 0.7
  var topP: Double = 0.95
  var maxTokens: Int? = nil
}

enum ModelPart: Sendable {
  case text(String)                         // append-only suffix
  case reasoning(String)
  case usage(Usage)
  case finish(reason: String?)
  case toolCall(ToolCall), toolResult(ToolResult), metadata(ResponseMetadata)
  case wrote(String)                        // a round's whole text when it is not the text shown; the Agent keeps it
}

// Core/Agent/ModelContract.swift (with ModelProvider below)
struct ModelPrompt { var system: String?; var messages: [ModelMessage] }
enum ToolChoice { case auto, none }
struct ModelRequest {                       // one round; the run's earlier rounds are replies at the end of the prompt
  var prompt: ModelPrompt; var tools: [ToolSpec]; var toolChoice: ToolChoice; var settings: GenerationParams
  var executor: (any ToolHost)?             // only for a model with runsTools
}
struct ModelTraits { var budget: ContextBudget?; var maxToolRounds: Int; var runsTools: Bool; var runsSubagents: Bool }

protocol ChatModel: Sendable {
  var descriptor: ModelDescriptor { get }
  var traits: ModelTraits { get }                       // default: no budget, no tool rounds
  func countTokens(_ request: ModelRequest) -> Int      // default 0; asked only with a budget
  func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error>   // exactly one round
}

// Core/Agent/Agent.swift and StepPreparing.swift
struct StopCondition { static func steps(_:), tokenBudget(_:); static let repeatedCall }
protocol StepPreparing { mutating func prepare(after:toolsOn:) async -> (ModelRequest, [AgentRound]); func finished(_:sent:) -> AgentRound }
struct Agent {
  init(model: any ChatModel, prompt: ModelPrompt, host: (any ToolHost)?, settings: GenerationParams = .init(),
       stops: [StopCondition]? = nil, preparer: (any StepPreparing)? = nil)   // defaults: model's limit, repeatedCall, ChatStepPreparer
  func run(resuming: AgentResume? = nil) -> AsyncThrowingStream<ModelPart, Error>
  func continuing(text: String, done: [ToolResult], calls: [ToolCall]) -> AsyncThrowingStream<ModelPart, Error>
}

protocol ModelProvider: Sendable {
  var source: ModelSource { get }
  func availableModels() async throws -> [ModelDescriptor]
  func model(for descriptor: ModelDescriptor) -> any ChatModel
}

/// One registry the UI talks to. It never branches on source.
@MainActor @Observable final class ModelRegistry {
  func register(_ provider: any ModelProvider)
  func allModels() async -> [ModelDescriptor]
  func model(for descriptor: ModelDescriptor) -> any ChatModel
}
```

The tool types are `ToolSpec`, `ToolCall`, `ToolResult`, `ToolStep` and `ToolHost` (T3). A model streams one round and proposes calls; the `Agent` runs them through the `ToolHost` and asks again (agent v2 K2a). Apple's models declare `runsTools`: the Agent hands them the host as the executor, asks once, and a stopped run of theirs goes on as a new turn (`continuing`). New Core fields are `Codable` with defaults so stored data still decodes.

## Repo layout

```
project.yml      XcodeGen spec          Design/            tokens, ListRow, glass primitives
App/             @main, AppState, DI    Features/          Chat, Threads, ModelPicker, Hub, Settings, Onboarding,
Core/            contract, registry,                       Decisions, Paper, Extract, Memory, Skills, Voice, ...
                 SwiftData records      Engines/           Apple, AnyRouter (+Auth), Local (Catalog, GGUF, MLX),
Controls/ Share/ widget and share                          MCP, Tools, Voice
                 extensions             catalog/           models.json, dev-models.json, decision-apps.json
Tests/ UITests/  unit and UI tests      formal/            TLA+ model of the local model lifecycle
scripts/         source-check, coverage, catalog, ux-score
.github/workflows/  ci, screenshots, verify-ui, perf, model-smoke, llama-xcframework, device-ipa, testflight, ...
```

## What the app does today

**Models and engines.** Apple Foundation Models, GGUF through `GGUFEngine` (b12811, Jinja templates for models llama.cpp cannot apply, Gemma 4 and Inkling formatters) and MLX through `mlx-swift-lm` (device only; the Simulator has no Metal GPU family). AnyRouter models come from `GET /api/v1/models` and stream over SSE with `include_usage`; `ModelKind` (chat, embedding, rerank, decision, image, speech, transcription, other) is parsed at the engine boundary from one `GET /models` per call (`modelsByKind()`); an entry no rule recognises is `other` and never listed, and the chat picker lists chat only. Image, speech and transcription rules are inferred (the public catalog has no such model yet). `ModelDescriptor` carries the catalog's input and output modalities (nil for local models and old cached lists). `ModelStore.listsByKind` holds every non-chat kind; `ModelRequirement` names the kinds it allows and the input modalities it needs, and the picker shows a segmented kind control only when a requirement allows more than one. `ModelStore.refresh()` still sends two catalog requests (the registry's chat list, then `refreshKinds()`). Local catalog: `catalog/models.json` is fetched with an ETag and bundled as the offline fallback, `dev-models.json` is behind a Settings switch, user HF repos and HF search are supported, CI checks every entry against Hugging Face. `FitPlanner` (weights, KV cache and 1 GB overhead against the process limit, mixture-of-experts from mmap, device classes of 4 to 16 GB) drives fit badges and "Recommended for this iPhone". Models unload on a memory warning and after 5 minutes in the background. A GGUF model keeps its llama.cpp context while its weights are loaded, with the planned size, so the next turn reads only the tokens its memory does not hold (`KVReuse`, as llama-server reuses a slot). A failed trim on a hybrid model, or a sliding window that no longer holds what a resume needs, reads the whole prompt again. Photos match by the sha256 of their scaled bytes. The 26B looped-core Inkling 2 Mini 1-bit build runs at about 0.3 tok/s and is badged "Experimental · slow".

**Chat.** Threads with pin, rename, delete and full-text search (`ThreadSearchScreen`), SwiftData-backed. Markdown in stable blocks with a streaming tail (text flows in at a steady pace that catches up with the backlog, and all at once with Reduce Motion; `MarkdownEmphasis` fixes bold next to quotes and colons and closes a bold still open while streaming), copy, regenerate, stop, select text, jump to latest, scroll anchor on send. The chat header shows the title and the model name left-aligned after the menu button, also on the start screen. The top right holds More (...) then a compose button (square.and.pencil) for a new chat; it hides on the start screen, where New chat stays in the sidebar. The reply footer is one row: large outline icons in the primary color (Copy, Share, Read aloud, Regenerate, 44pt hit areas, one size), the sources and memories icons when present, the model name as a short caption, and a trailing "…" (`reply.more`) that opens the reply details sheet with cost and speed. At accessibility sizes the caption moves to its own line. A preset that leaves a blank selected ("[a topic]") shows up to three suggested fills as bordered capsules where the suggestion chips sit (`ComposerPlaceholderChoices`); a tap fills it and selects the next blank. Text size (-2 to +3 steps) and font (System, Serif, Rounded) are settings. Per-thread tools, custom instructions and thinking flag. Changes show as one quiet line (symbol and caption between hairlines, `chat.event.<kind>`) above the question sent with them: "Switched to <model>", "Thinking on/off", "Task mode on: tools can run" / "Chat mode"; a compaction stays the `CompactionDivider` under its last message. `ChatEvents.make` is the one pure function; each reply stores the thinking and tools settings it was sent with (`MessageRecord.thinkingWasOn`, `toolsWereOn`, nil on old replies). Not shown: edits to the chat instructions. "Start a new chat after" delay, resume after a kill, a cold launch applies it. Offline mode skips cloud models; web tools stay listed in the request and answer that they are offline. A context meter and "Compact conversation" sit in the More menu; compaction runs at the model's `ContextBudget` trigger (device 70% of the window less the answer's reserve, cloud min(80%, 64k)).

### Reply parts

Decisions D25 and D27. `ReplyParts.make` builds the list from a message and `isStreaming`; one view per part: `ReasoningRow` ("Thinking…", "Thought for Ns"; local models go through `ReasoningSplitter`, SSE through `reasoning_content`), `ToolChainView` (folds to a sentence from `ToolChain.summary`), `MarkdownReply`, `AttachmentCard` and a zoomable image viewer, `SubagentCard` (unit 5: rendering and data from `ToolStep.children`; the engine side shipped as D28 S1), `CompactionDivider`. `TraceRow` statuses: running, done, failed, denied, awaitingApproval, cancelled. Done calls fold once the answer starts; failed, denied and cancelled calls stay. Each tool row has a display sentence (`ToolRowLogic.title`: "Read a post by @user", "Saved a memory", MCP names spelled out) and, once done, a one-line result hint (page title, "N results", "= value"); open, it shows the result (JSON indented) before the arguments, and long links cut in the middle. The model's tool digest keeps its own fixed words (`ToolRowLogic.digestTitle`, agent v2 U10): new row wording never goes there. The approval card is inline. Not doing: a second renderer per part, parts as their own table, markdown images from the web (privacy).

### Tools, apps and the rest

**Tools and agent (D24, D28).** Built-in tools carry a side-effect class (`read`, `sensitiveRead`, `write`, `external`) that decides approval; writes and external calls ask every time, with no "always allow" (LA1). Tools: clock, calculator, `web_search` (Exa without an account, AnyRouter search when signed in), `fetch_url` (reads x.com posts through the official oEmbed endpoint; only the post id goes to `publish.x.com`), `read_attachment`, `ocr_image` (LA3), `memory` and `search_chats` (cloud), `decide`, `delegate_task` (cloud), `propose_skill`, `read_skill`, `notes`. Data-out rules: an address leaves without asking only when its host is in the user's own messages of this chat. Local models without a tool loop get `WebGrounding` (a search before the send, T15). The `Agent` saves a run at each step (`AgentRunRecord`); a killed app shows an interrupted reply with Retry, and a pending approval comes back after a relaunch. Memory: `MemoryRecord`, Settings > Memory, a capped profile frozen per thread, lexical recall with a relevance floor (share above 0.27 of the question's content words) plus on-device NaturalLanguage embeddings for strong meaning-only hits, "Used N memories" in the footer. Skills: 16 bundled (steps for small models: numbered one-line steps, at most 150 tokens each, in `BundledSkills.swift`: read-link for web pages and x.com posts, analyze-content, digest-content, build-artifact for one self-contained HTML file, and one per preset family), a preset names its skill (`PromptPreset.skill`) and that skill's steps go in the question's injected context on every model source with no word match (device chats keep the word-match pick as fallback), the user's AnyRouter hub skills (`GET /api/v1/hubs/sync`) and SKILL.md URL imports (https, 64 KB); skill text is untrusted and grants no tools. Subagents run on cloud models only: read tools, at most 4 requests and 30,000 tokens, one summary back.

**Welcome.** First launch shows the logo, one line, a primary "Log in to AnyRouter" button (Clerk sign-in sheet) and a plain "Use local models only" button. Skip goes to chat on Apple Intelligence, else to the one-model local download step.

**MCP.** `Engines/MCP/` is a small client (initialize, tools/list, tools/call, session id, JSON and SSE bodies; answers capped at 4 MB; bodies and the AnyRouter SSE stream are read in chunks through `forEachChunk`). Signing in connects `https://anyrouter.dev/api/v1/mcp` with the same Keychain token (31 tools, 26 from Firecrawl) and signing out disconnects it. Settings > Integrations holds per-tool switches, tool sources (`ToolSourceCatalog`), and custom servers (URL plus optional bearer token in Keychain). Only read-only tools start on; a custom server's read-only hint does not waive approval. The @ list in the composer shows plugins and the newest files of the chat.

**Apps (D29).** `DecisionsService` runs `POST /api/v1/decisions` for the Decisions screen and the `decide` tool: four bundled apps from `catalog/decision-apps.json` (email triage, receipt sort, traffic sign, tone check), shown with Paper and Extract in one sectioned native list ("Read & extract", "Decide") built by `AppsLogic` from `AppEntry` (adding an app is one case there), a custom decision can be saved as an app (SwiftData `SavedDecisionApp`, swipe to delete), signed out the decision rows say "Sign in to run" and the runner hides the model pill, Yes/No, Choice and Score builders (Score starts at 10 levels), photos (PNG, JPEG, WebP; at most 4; re-encoded on device, location metadata dropped), the shared live camera, samples, Recent runs. Paste: `PasteLogic.detect` runs in the composer on a block that was just pasted (never on the clipboard) and shows a chip that opens the details; it is no longer an app, and only plain text goes to a decision model. Paper (D39): Scan Page opens the shared camera in page mode (live page border, automatic photo once the page is held still for a second; the composer and Decisions never use this mode), or a photo, a PDF or the system document scanner is chosen (at most 6 pages); the page is read by a model that reads images (`PaperModelReader`, one request per page under `PaperLogic.prompt`, `ModelPickerSheet` narrowed to vision models) or by Vision on the device (text and tables, no formulas), and the footer under "Read with" says which and where the page goes; the result has three views, Page (MarkdownUI with SwiftMath formulas, `PaperPageView`), Markdown (editable source with `$...$` LaTeX) and Photo (the scan), with Copy, Share, Save as Artifact (one `paper.md` through `ArtifactStore.save`, listed under Artifacts, where formulas show as LaTeX source), Export PDF (`PaperPDF`, the Page view as one long page), Send to Chat (new chat, Translate, Summarize, Split This Bill) and Read Again after the reader changes. Paper is also the app's one way to read text from a photo: "Read text" in the composer's + menu, the read-a-photo use case, a copied image and photos shared from another app open it as a sheet on its device reader (`ShellModel.presentPaper`), and the Shortcuts action "Read Text from Image" (`ScanTextIntent`) runs the same reader without opening the app. Every on-device read of a photo, attachments included, goes through `ImageTextReading` (Vision document recognition, which keeps tables); `TextExtraction.ocr` is only its fallback. Extract: photo, PDF or document camera, on-device text (`ImageTextReading`), presets (receipt, bill, invoice, email, custom), any chat model, each field with a quote located in the source; `AnyRouterOCRReader` (`POST /api/v1/ocr/extract`, 5 MiB cap) is an opt-in switch. Each app picks its model in `ModelPickerSheet` with a `ModelRequirement`. Entry: sidebar Apps section and composer "Decide about this" and "Extract fields". A sidebar row, a model pill and bottom action bars follow D15.

**Artifacts (D38).** The sidebar row under Apps opens one list: "On this device" (artifacts the chats made, with a published one shown once) and "On AnyRouter" (the signed-in user's list from `GET /api/v1/artifacts`). Search by title, swipe to delete the device copy or share an unlisted or public link. A page or SVG opens in a web view with no network and no file access outside its folder, Markdown as text, other kinds as source, and an AnyRouter-only artifact links to its page. Signed out or offline the device section still works. `-ARDemoData YES` seeds two device artifacts and three published ones.

**Voice (D17).** Dictation (mic button, live text, language badge, permission pre-prompt) and spoken replies (sentence streaming, stop on new input). Settings > Local Models > Voice lists STT and TTS engines with Get, Delete, default and Test. WhisperKit STT (tiny to large-v3 turbo compressed) and TTSKit Qwen3-TTS 0.6B are catalog entries sized by `VoiceFit` (resident memory at most half the chat memory budget). Voice Mode cover: with no speech model installed, the voice button offers a download that runs in the background (`VoiceHub.voiceDownload`); Not Now falls back to the System engine. TTSKit has no Vietnamese, so Vietnamese uses the System voice.

**Local inference and multimodal.** Photos reach llama.cpp models through `mtmd` and a catalog `vision` field (`mmprojFile`, `imageSide`, `optional`); the projector counts in the fit check, and a text-only model gets a note naming a vision model. Device engines get each photo's on-device text recognition in the message. Camera, Photos and PDF attachments work with Quick Look. The composer, Decisions and later the OCR app share one full-screen live camera (`Features/Camera`: several photos per visit, flash, flip, Open Settings when access is off); Extract and Paper use the system document scanner for page scans. Device tool calling works only for Qwen, Llama 3 and Gemma families, behind the switch.

**Settings.** Root list fits one iPhone screen: account card; Models (Local Models with Advanced > Catalog Sources, AnyRouter Models); Chat (Responses with Advanced, Presets, Integrations, Memory, Skills, Chat Behavior); App (Shortcuts & Controls, Theme, Privacy, About). Delete All Conversations is in Privacy. Row icons come from `SettingsIcon` and `ARPalette` (one mono tint, a tile color per page). `scripts/source-check.sh` fails on `Color(red:`, `Color(hex`, `UIColor(red:` and `.foregroundColor(` in Features/, and on duplicate file names or types named like Swift Testing types. AnyRouter Models: search, sort (Top this week from `/analytics/top-models`, Newest, Cheapest, Free, Name), filters, Star and Hide, Set as Default. Every model owner has a logo (`Design/model-brands.json`). Inline cards (tool approval, queued message, attachment card and chip, code block) share `cardSurface()`; `scripts/native-ratchet.sh` also flags `.rect(cornerRadius:)`, `.system(size:)` and fixed `.frame(width: N)`.

**Entry points.** App Intents and App Shortcuts (Ask AnyRouter, Reply to this, Fix my English, headless Run preset, Summarize, Translate, Ask with model, Read Text from Image, New chat, Start voice, Read text), Control Center and Lock Screen controls (`Controls/`), a Share extension through the App Group `group.oneni.anyr.app` (it degrades with a message where App Groups are unavailable, such as a free-Apple-ID sideload), read text from a photo (Paper), Reply helper, clipboard offers.

**Diagnostics and verification.** `Telemetry` boundary in Core, MetricKit store (newest 20), optional Sentry behind `SENTRY_DSN` with a Privacy opt-out, Settings > Diagnostics (memory and stall rows, main-thread watchdog, failures such as "No cloud models" with Retry). A TLA+ model of the model lifecycle (`formal/`) is checked by TLC in `verify-formal.yml`.

**CI.** `ci.yml` builds and tests on the iOS Simulator and gates 100% lines on Core and on logic, stores, view models, the AnyRouter engine, the catalog and downloads (`scripts/coverage-gate.sh`). Other workflows: screenshots (iPhone and iPad, light and dark), verify-ui (accessibility audit journeys), perf, model-smoke (real GGUF through `GGUFEngine`, installer, downloads, Apple availability), ipad-ui, mac (unsigned Designed-for-iPad build, a compile check only), device-ipa (unsigned IPA after CI, docs/sideload.md), testflight (a `v0.1.*` tag only, D36), llama-xcframework, gitleaks (also bans the reference names), catalog. An iOS-only change needs no local build.

## Native UX & performance

Rules (D15): 44 pt hit areas, text styles only, no glass on glass, semantic colors that pass contrast, haptics never per token, Reduce Motion respected. Perf metrics M1 to M5 come from the Simulator on a shared runner and only rank changes; a change counts only when it moves the mean by more than twice the spread across 3 runs of 5 iterations.

Accessibility audit rule: "Contrast nearly passed" is a note in the attachment, not a failure. It fires on the system's secondaryLabel text (section headers, subtitles), which the HIG prescribes for that role. "Contrast failed", clipped text, hit areas and Dynamic Type still fail.

| ID | Metric | How CI measures it | Current reading |
|---|---|---|---|
| M1 | Cold launch to responsive | `XCTApplicationLaunchMetric`, signposts split container, engines, auth, hub | About 4 to 8 s, mostly Simulator and XCUITest; our signposts add up to about 0.3 s |
| M2 | Chat scroll | `XCTCPUMetric`, 8 swipes on a 200-message thread | About 10 s, dominated by the accessibility runtime in the test, not by the app; device target: hitch ratio under 5 ms/s |
| M3 | Streaming cost | 1,000 tokens at 50 tok/s, CPU and memory minus an idle control | One core busy for the whole reply; peak 89 MB. This is what U3 targets |
| M4 | Picker open | 500 models, tap to first row | 8 s more CPU than a 6-model control (U9) |
| M5 | First usable model | cloud list delayed 5 s, `models.firstUsable` | 2.4 s; target under 2 s whatever the delay |

## Voice roadmap

Open: Moonshine streaming STT for Vietnamese and English once the language is known, VieNeu-TTS through llama.cpp, Moonshine TTS voices (V6b, V7 below). A Vietnamese voice licence could not be verified. Refused: MMS-TTS (non-commercial); Piper `vi_VN` (its phonemizer is GPL-3.0).

### On-device eval list (the CI Simulator has no microphone)

- STT: word error and real-time factor on fixed 30 s English and Vietnamese clips for the System engine and Whisper base, small and large-v3 turbo compressed, per device class, with thermal state.
- Language detection: 20 short clips (10 English, 10 Vietnamese, 5 mixed) through both detectors; wrong picks and seconds until the badge settles.
- TTS: time to first audio and real-time factor for one English and one Vietnamese sentence per engine; the quality tier (`default`, `enhanced`, `premium`) of the best Vietnamese system voice on a clean install.
- Memory: peak footprint with a Whisper model loaded next to a 3B chat model on a 6 GB device. `VoiceFit` uses 2.2 times the download as an estimate until this runs.

## Open work

Ids are stable. Delete a line when the task is done.

**Release and CI**
- IAP1 Top up AnyRouter credits with an in-app purchase (StoreKit 2 consumables, server-side receipt check on anyrouter.dev, restore not needed for consumables). It becomes the out-of-credits fix in `ModelUnavailableReason` and the reply failure's action (D37).
- AS1 Owner: enable Sign in with Apple on the production Clerk instance, because the sign-in sheet offers Google and GitHub (App Review 4.8). A native Apple button may also need `com.apple.developer.applesignin` on the App ID and in the entitlements (not checked).
- CK1 Owner: confirm the Clerk Native API is on for the production instance, then sign in on a phone. A 401 "Clerk token verification failed" from `POST /keys` means the server must allow the native app. After a confirmed phone sign-in, delete `OAuthClient`, `LoopbackCallback`, `PKCE` and their tests (D9).
- F1 Device smoke on iPhone and iPad: sign-in, Apple chat, GGUF and MLX download and chat; background downloads stay device-only; camera: allow, deny then Open Settings and return, flash, flip, rotate to landscape, 4 shots then Use, composer and Decisions.
- E1 TestFlight build 3 of 0.1.1 is valid and in both groups. External review still needs a phone number on the beta contact. Uploads run from `v0.1.*` tags only (D36).
- F7 Mac: screenshots wait for a TestFlight install on a real Mac. XCUITest cannot drive "Designed for iPad", and a Mac refuses an ad-hoc signed iPad app, so CI only builds it.
- F8b Compare screenshots with the reference mobile screenshots. F8c UX scorecard (`docs/ux-rubric.md`, `scripts/ux-score.py`, `ux-score.yml`) stays a work in progress.
- F19 Part 2: XCUITest flows for every screen in a separate ui-tests job on iPhone and iPad.
- F21 UI E2E against prod AnyRouter, gated on `ANYROUTER_E2E_API_KEY` (skipped when absent, never on fork PRs).
- F23 CI speed and cost: one build for many tests, compilation caching, path-aware jobs, Xcode-free checks on Linux.
- F24 UI test matrix: one iPhone per push, nightly device matrix, Dynamic Type and landscape.

**Models and engines**
- C10 Photos for local models: run `testNamesTheColorOfAPhoto` in model-smoke and on a device.
- F5 Bundle Inter (OFL); syntax highlighting in code blocks.
- F17 Engines read `ThreadRecord.thinkingEnabled` (chat template switch for Qwen3 and Gemma 4, AnyRouter `reasoning` option).
- S2 Core inference types with defaults and `validated(for:)`: `FlashAttention`, `KVCacheScheme`, `SpeculativeMode`, `ContextPolicy`, `InferenceSettings`.
- S3 Catalog: Ministral 3 3B Instruct, Phi-4-mini-instruct, Qwen3.5 4B, with golden prompt tests per family.
- S4 Benchmark runner in Core, Settings > Developer screen, JSON export (same prompts, greedy, cold and warm, 5 runs, thermal state).
- S5 GGUF flash attention and KV type (q8_0, q4_0) from `InferenceSettings`; quantized V needs flash attention on.
- S6 `ReasoningTracker` state machine and `.strip` history policy with tests for tags split across chunks.
- S7 `ContextPolicy`: grow `n_ctx` or the MLX window up to a ceiling, else trim or fail, with a one-line notice; replaces the fixed MLX `maxKVSize`.
- S8 MLX MTP drafters (Gemma 4, Qwen 3.5) as catalog `companions`, token-parity check, "Speculative: on/off (reason)" row. S9 MLX TurboQuant KV behind an Experimental row, off by default, after S7.
- MK1 Image generation app on cloud image models: an engine for the images route (check the docs for it), a feature folder, `ModelRequirement(kinds: [.image])`. Replace the inferred image sample in `ModelKindTests` with a live entry when one is listed.
- MK2 Cloud speech and transcription models as voice engines: decide in `Engines/Voice` whether `.speech` / `.transcription` catalog entries join `VoiceModelKind`'s catalog or stay apart.
- MK3 Embeddings and rerank clients (memory recall, Extract ranking) with a default model id in settings, no picker.
- MK4 OCR as a model kind, only once the catalog lists OCR models (`AnyRouterOCRReader` is a route today).
- MK5 One catalog request per refresh: the registry's AnyRouter listing and `refreshKinds()` each fetch `GET /models`.
- Later: GGUF speculative decoding (MTP, DFlash) and TurboQuant KV need an xcframework with `common/` (D14); EAGLE-3 drafters are too large for phones.

**Agent and tools**
- An in-app preview of the HTML that build-artifact returns is not built: the page arrives in a code block to copy or save.
- L1 Live suite in `model-smoke.yml` and the on-device list: LA11 tool-calling prompts, memory recall on a device with Apple's contextual embeddings, the real Apple extraction call.
- LA11 Tool-calling eval set (about 20 prompts per engine); no engine gets tools on by default without a pass.
- LA2 Settings > Integrations > "On this device" with per-tool switches; sensitive tools off by default. The `DevicePermissionBroker` exists with a fake-only system seam; the live system and its usage strings come with the first device tool.
- LA4 `calendar_search` and reminders search (EventKit, 20 results). LA5 `reminder_create` and event creation behind a confirmation card. LA6 `contacts_lookup`. LA7 `place_search` (MapKit) and `weather` (WeatherKit capability from the operator). LA8 `translate_text`.
- LA9 Taint rule in `ExfiltrationGuard` (after a sensitive read, outbound tools ask for the rest of the turn), spotlighting of tool output, one-time notice when a sensitive result goes to a cloud model.
- LA10 Tool selector by group; `AppleDynamicTool.maxTools` 8 to 4; result budget from `tokenCount(for:)` on 26.4 and later. The 4-tool cap and its order are in.
- LA12 `AskAnyRouterIntent` returning an answer to Shortcuts (read tools only). LA13 `run_shortcut` for user-registered shortcuts, asks every time. LA14 Tool calling for MLX through the `mlx-swift-lm` processor, GGUF once `common/` exists. LA15 Later: Siri AI tool intent (iOS 27.3, internal TestFlight only). LA16 Later: Core Spotlight index of chat titles, off by default.
- [x] U5 Agent v2 prefix probe: `PrefixStabilityTests` records every request of scripted cloud and local chats; known breakers wait on U6, U7 and U8; the turn after a tool run has no unit yet (28f46aa).
- [x] U6 Agent v2 injected context stored on its question (`MessageRecord.injectedContext`): recall, web results, device skill and @mention hint sent again byte for byte; replayed only to the model that answered; Forget and Delete clear it (a97ac21, 0e4d6eb).
- [x] U7 Agent v2 one tool list per chat (`ThreadRecord.toolSnapshot`, new tools at the end): offline keeps web tools listed ("Not available: offline"), cloud chats list the file tools from the first message, an @mention in a tools-on chat adds and keeps the skills index (03f8566, bec0aeb).
- [x] U8 Agent v2 profile snapshot holds each item's text: an edit applies from the next chat; Forget, Delete and the scope switches still apply now (35eba14).
- [x] U10 Agent v2 fixed bytes: the chat request body and its tool schemas go out with sorted keys (golden test), and the tool digest is fixed English without cost (cd54aab).
- [x] U1 Agent v2 cloud usage: cached_tokens and cache_creation_input_tokens read into Usage (0 when absent), usage.cost when present, Cached, Cache write and Cost in reply details (821138f, 0f66f20).
- U15 Agent v2 Apple session reuse, device A/B: run `AppleSessionDeviceTests` on a device (`RUN_DEVICE_EVALS=1`), read its "Apple session reuse A/B" line; if the verdict is "drop", set `AppleFoundationEngine.reusesSessions` to `false`.
- [x] U16 Agent v2 cloud cache hints: chat rounds (and a chat's subagent) send `session_id` = thread id from `ModelRequest.sessionID` (K3c's field); `ModelMiddleware` (D35) lands with `CloudCacheMiddleware`; `cache_control` ephemeral on the system text and last message for Anthropic models is built and tested but off (`CloudCacheMiddleware.breakpointsOn`) until `CloudCacheLiveTests` passes with `ANYROUTER_E2E_API_KEY` (unproven: no key yet); judges send `cf-aig-skip-cache: true` (e9997af, 9e692b0, CI 46211335322).
- [x] U18 Agent v2 one context budget: `ContextBudget` (window, reserve, trigger) feeds result clearing and compaction; reserve is the request's max output tokens, else 700 up to 4K and 1,024 above, at most half the window; a device chat compacts at 70% of window less reserve, a cloud chat at min(80%, 64k); E3 test: 200 English and Vietnamese turns on Apple's 4,096 window, every request fits, at most one summary per request and per send (07828c0, CI 46216528888). GGUF's own trim still runs until lane C's GGUFEngine PRs land.
- [x] U20 Agent v2 compaction inside a run: when the next round does not fit, old results clear first (error results last), then the chat before the question folds into one summary, once a run; the round names it in `ModelRequest.contextBreak` (clearedResults or compaction), which the prefix probe reads as its planned break; E4 extended (RunCompactionTests, an error survives clearing) (1e141f2, CI 46218926274; 32ba106 drops an unreachable cancel check).
- [x] U22 Agent v2 short app prompt: every chat's system message starts with `AppPrompt.text` (static, version 2, 148 tokens by TokenCountLogic, at most 150, no date or counter; says when to call a tool, to give complete arguments, send independent reads together, answer from tool results, keep notes current, and recover once from a failure); golden test AppPromptTests. LA11 (model-smoke tool eval) not run (5eccbed, CI 46225798882).
- [x] U23 Agent v2 tools picked per thread on device: at a device chat's first message and the first after a compaction, ToolPickLogic gives the four slots to the tools whose words (name, description, English and Vietnamese hints) match the question, the fixed order filling the rest; the chat keeps the names (ThreadRecord.toolPick) in between; no embeddings. ToolPickLogicTests: 8 tools, 20 questions, fixed four 12/20, the pick at least 18/20 (3c22726, CI 46228129817).
- [x] U24 Agent v2 read calls run together: in a round, .read calls run at the same time through the run's ToolRunScope; writes, external calls and repeats wait and keep their place; results reach the model in call order. ReadCallsTogetherTests with gated fake tools (2cda43f, def1b32 test order fix, CI 46239740284).
- [x] Flaky `ToolRegistryTests` ocr_image test: real Vision OCR outlasted the tool host's 20 s deadline on the CI Simulator (xcresult of 46200822720); `ToolRegistry` now takes the ocr_image reader and the test passes a fake that reads only the stored photo's bytes; Vision stays covered by ExtractSessionTests (8f88af4, CI 46208694914).
- T7 Local GGUF and MLX tool calling beyond Qwen, Llama 3 and Gemma: chat-template tool rendering and parsing per family. Until then `WebGrounding` covers search.
- Open from the loop: `decide` runs without asking and has no switch; Deny on resume and local resume are untested; "Remember this" on the user's own bubble; editing a stored skill.

**Multimodal (later)**
- R3 MLX vision through `MLXVLM` (device only). R4 `FrameSampler` for video (at most 1 frame per second, 8 frames, long edge 512 px). R6 Audio input through `mtmd` with Gemma 4 E2B. R7 ImagePlayground sheet behind an availability check. R8 `ImageGenerationEngine` with a Core ML Stable Diffusion engine and an Images screen. Not planned: video and music generation on phones.

**Apps**
- PA1 Paper on a phone: scan real pages (printed, handwritten, a formula sheet, a table) with a cloud vision model and a local one, and check the formulas, the inline baseline and the six-page cap. Also check the live page border lines up with the page in portrait and landscape and with the front camera, that the automatic photo comes after a second at rest, and the exported PDF. Nothing of the camera or a real model runs in CI. PA3 Straighten the automatic photo with the detected corners (the system scanner does; the shared camera hands over the photo as taken), and outline text and formulas inside the page only if the operator wants more than the page border. PA5 Draw formulas in chat replies with the Paper providers. PA6 Ship only the Latin Modern math font (SwiftMath bundles twelve, 7.4 MB).
- AP1b Each decision app as a Shortcuts action. AP6 Screenshots of Decisions and Extract, light and dark. AP7 Decision apps signed out through a chat model (needs a prompt-and-parse path, not the `/decisions` endpoint).

**UX and performance**
- U3 Streaming path: flush streamed text at most 20 to 30 Hz (`TextPacer`/`PacedText` release text about 30 times a second at a rate that follows the backlog), write the record on finish and every 2 s as a checkpoint, stop reading content in the list body (M3).
- U4 Row identity: an equatable `MessageRowModel`, actions through the environment, one cached theme, an ordered array kept in the view model.
- U9 Picker and Hub lists: lazy containers, sections cached in `ModelStore`, a 150 ms search debounce, per-card progress observation (M4).
- U14 Accessibility: zero audit issues on the main screens. U25 Dynamic Type audit at the largest accessibility size on home, chat, picker and Settings.
- U15 Thread search with a predicate fetch and debounce, once a measurement shows a need. U17 Deep links and an opt-in Spotlight index. U18 Chunked SSE read, only if M3 on the real SSE path shows it.
- The second device IPA after CI is gone: `ci.yml` `device-build` packages the IPA from the compile it already did.

**Voice**
- V6b Later: Moonshine TTS voices for Vietnamese. V7 Later: Moonshine streaming STT; VieNeu-TTS through llama.cpp.

## Artifacts

Contract: https://anyrouter.dev/artifacts.md and https://anyrouter.dev/docs/api-reference/artifacts. Decision D38.

Today: a cloud chat makes and changes artifacts with `create_artifact` and `update_artifact` (`ArtifactStore`). `ArtifactRecord` holds the local id, title, entry, file paths, revision and the AnyRouter id, version and visibility; the kind comes from the entry. Files are under Application Support/Artifacts/<id>/<path>, with the kind table and path rules from the guide. A chat delete takes its unpublished artifacts, and Delete All Conversations takes all. The Artifacts sheet (sidebar row under Apps) lists the device's artifacts and the signed-in user's AnyRouter artifacts as one list, and opens each (D38).

Open:
- AR1 A card for each artifact in the reply that made it, opening the same viewer. The tool's answer already tells the model the user opens it from a card.
- AR2 Publish from the app (`POST /api/v1/artifacts`, private by default, asks every time), then change visibility and delete on AnyRouter. Until then no device artifact gets an AnyRouter id on its own.
- AR3 Draw an AnyRouter-only artifact in the app. Today it opens in the browser.
- AR4 Confirm the list item fields with the server team and put them in the docs: the app reads `id`, `title`, `kind`, `visibility`, `updated_at`, `created_at`.

## Open questions (operator)

- Q6 Verify-later sign-up is a Clerk dashboard setting, not code. Until it is off, new users are verified before the app gets its key and the Settings "Verify your email" row never shows. The server must also return `email_verified` from `/me` (duyet/anyrouter#8468). The app treats a missing field as verified.
- Q7 "No cloud models" on a signed-in device: the public catalog decodes fine, so the cause is on the signed-in path and is not proven without a key. The reason and Retry now show and Diagnostics keeps it. If it happens again, read the Diagnostics line.
- Q8 The reply details sheet shows only what a message stores. Not stored: tool call duration, agent rounds, granted approvals, reasoning tokens, cost breakdown, context used, prompt sections with token counts, per-reply compaction events, finish reason. Which should the loop and engines record (one optional, decode-safe field each)?
- Q9 Decisions photos: confirm the server returns 400 `invalid_images` when a backend cannot read images (the app maps it to "This model can't read photos"), and what an empty `state` with photos does.
- Q10 Model picker "Not available" (01be7d1): the "Get credits" link `https://anyrouter.dev/dashboard/credits` is a guess; confirm the URL. The "Hide models that need your key" filter no longer changes the list (models that need a key always sit under Not available): remove it or give it another job?
- Q11 "Scroll to bottom not working" (operator) also names "finishing a reply doesn't land at the end". D27 says a reply that ends leaves the reader where they are (`ScrollFollow.settle(.streamEnded) -> .stay`), with the question settled at the top, so a reply longer than the screen ends below the fold by design. Which wins: keep D27, or scroll to the end when a reply finishes?

## Out of scope

Projects, RAG and vector databases, a local API server, a system monitor, remote LAN, cloud sync, a macOS target other than Designed for iPad, video and music generation. Keep a "Coming soon" slot only where the reference mobile layout shows one; do not delete a surface.
