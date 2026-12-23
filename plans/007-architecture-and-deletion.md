# Plan 007: Architecture review and deletion

> **Executor instructions**: This plan is a ranked review plus work units. Each unit lists its files; two units never
> share a file, so units of one wave can run in parallel. Workers edit files and never run git; the reviewer reads each
> diff and commits by path. Wave N+1 starts only after wave N is on main. If a file in your unit was changed on main in
> the last hour by someone else (`git log origin/main --since="1 hour ago" --name-only`), skip that file and say so.
> When a unit lands, tick it in "Work units" and update the status row in `plans/README.md`.
>
> **Drift check (run first)**: `git diff --stat 6162ca9..HEAD -- App Core Design Engines Features Tests UITests scripts .github`.
> Line numbers below are from `6162ca9`. On a mismatch, read the live code before you edit.

## Status

- **Priority**: P1
- **Effort**: L (19 units)
- **Risk**: LOW for waves 0 to 2 (deletions), MED for wave 3, HIGH for wave 4
- **Depends on**: none
- **Category**: tech-debt
- **Planned at**: commit `6162ca9`, 2026-12-04

## Why this matters

The app is 48,560 lines of Swift in App, Core, Design, Engines and Features, with 50,300 more in tests. A review of every
module (seven reviewers, one per module boundary, plus a script that lists symbols with no reference) found the code
mostly in good shape: pure `*Logic` types with tests, one `Agent` loop, one registry. The weight that is left falls in five groups:

1. About 5,200 comment lines in app code and 1,900 in tests. Many restate the code or tell history that git already holds.
2. Symbols that only tests call, and a few that nothing calls (about 900 lines with their tests).
3. One fact held in two or three places (model abilities, question kinds, sheet flags, run status).
4. The same 5 to 30 lines pasted at 4 to 9 call sites (HTTP status checks, tool deadlines, document loading, CI setup).
5. `ChatViewModel` (1,409 lines) owns six unrelated pieces of state.

Eleven real bugs came out of the same read. They are listed first because a user can hit them.

## Method

Reviewers read every Swift file of their module and proved each "unused" claim with `rg` over App, Core, Design,
Engines, Features, Tests and UITests. Nothing was compiled: CI is the only compiler (AGENTS.md "Hard rules"). Claims
marked *unverified* were not re-read by the plan's author.

## Bugs found (fix before refactors)

| # | Bug | Evidence | Fix | Unit |
|---|---|---|---|---|
| B1 | Switching chats while a reply streams leaves it unfinished: the stream task holds the view model weakly, the screen drops the model, so `finish` never runs (no footer, `LiveReplies` keeps the id, the run record stays) | `Features/Chat/ChatScreen.swift:160-161` (`chat?.stop()` then a new model), `ChatViewModel.swift:645` (`stop` only cancels), `:888` (`Task { [weak self] in`), `:1001,1020` (`self?.abandon`, `self?.finish`) | Hold the model strongly in the stream task; `finish` and `abandon` already clear `task`, so the cycle ends with the stream | W3-A |
| B2 | Between `send()` and `phase = .streaming` the chat is idle while the tool router waits on the network: Stop does nothing and a second send can start | `ChatViewModel.swift:456-464,729-744`, `ChatScreen.swift:183` | Set the phase before the router call and keep that task in `task` | W3-A |
| B3 | A queued message drops its @mentions and leaves the chips on the composer | `ChatViewModel.swift:478-485,493-509` | Carry mentions and the preset skill on `QueueItem` (optional fields) | W3-A |
| B4 | A decision run saves the live form, not the form that ran, when the user edits during the call | `Features/Decisions/DecisionsStore.swift:197-208,224-230`, `DecisionRunnerScreen.swift:21-31` | Capture the request fields before the `await`; ignore a result whose run is no longer current | W3-B |
| B5 | Extract can load a new document during a run; the fields then point into the wrong text | `Features/Extract/ExtractSession.swift:121-147,187-209` (Paper has the guard at `PaperSession.swift:97`) | `guard phase == .idle` in `load`; disable the source menu while busy | W3-B |
| B6 | GGUF with a photo trims the chat against the wrong context size, so a long chat fails with "needs N tokens" where trimming would have fit | `Engines/Local/GGUF/GGUFEngine.swift:154-159`, `LlamaModel.swift:209-215,387-389`, `LlamaLoadPlan.swift:37-41` | Compute the image context cap before trimming | W3-C |
| B7 | The bundled catalog JSON is decoded again on every send, inside the generation gate | `Engines/Local/Catalog/CatalogService.swift:27-32`, `BundledCatalog.swift:7-13`, `GGUFEngine.swift:228` | Cache the decoded document in the actor | W3-C |
| B8 | One tool without a name makes a custom MCP server show no tools | `Engines/MCP/MCPClient.swift:70-76` | Skip the bad tool, as `ModelsResponse.swift:190` skips a bad model | W3-D |
| B9 | A search of only spaces hides ungrouped models in the hub; the Settings "N installed" count leaves out models that left the catalog; a failed read-aloud sentence leaves the row "speaking" | `Features/Hub/HubScreen.swift:52,60,69`; `Features/Settings/SettingsScreen.swift:61` against `LocalModelsScreen.swift:24`; `Features/Voice/ReplySpeaker.swift:106-114` (*unverified*) | Trim once; one installed helper; clear the queue on failure | W3-E |
| B10 | `workspace_eval` runs model-written JavaScript with no way to stop it: `while(true){}` outlives the 20 s deadline because the task group waits for it | `Engines/Tools/Workspace.swift:139`, `BuiltInTool.swift:78-87` | Operator call: remove the tool, or run it on a thread the deadline can abandon. Not done in this plan | open |
| B11 | Three nightly workflows start at 03:17 in one concurrency group that keeps one waiting run, so one is dropped each night; simulator workflows other than CI take the newest Xcode 26 although CI pins 26.5 for a linker reason | `perf.yml:18,23`, `verify-ui.yml:27,32`, `model-smoke.yml:36,47`, `e2e.yml:7`; `ci.yml:36-41` against `perf.yml:38`, `screenshots.yml:44,107`, `e2e.yml:36`, `model-smoke.yml:72` | Spread the crons; one Xcode selection step | W4-G |

Also seen and left to its owner: `project.yml:228` keeps `Journeys/**` out of `AnyRouterUITests`, but `tabsControl` and
`replyText` live in `UITests/Journeys/JourneySupport.swift:276-288` and flows tests use them (plan 006 status row names the same build failure).

## Findings by module (ranked inside each)

### Core and App
- **C1 Dead probe.** `App/LabelClipProbe.swift` (166 lines, "Temporary... Removed with the fix"), `UITests/LabelClipProbeTests.swift` (77), reached through `App/AnyRouterApp.swift:32-38` and `App/DemoData.swift:64-65`. It never fails and launches the app about 30 times per run.
- **C2 `AgentGraph` is 4 of 11 events live.** `Core/Agent/Agent.swift:217,237,278` feeds only `.fits`, `.calls`, `.noCalls`, `.resultsIn`; the other seven exist for `Tests/Core/AgentGraphTests.swift`. `Features/Chat/AgentRunLogic.swift:12-16` derives the node a second time from stream parts.
- **C3 Model abilities have three owners.** `ModelCapabilities`, `CloudInfo.supportsVision/supportsReasoning` (`Core/CloudInfo.swift:29-30`) and `inputModalities`; readers disagree: `AttachmentLogic.swift:114` reads both, `PickerRow.swift:23` the capabilities, `ModelFilter.swift:52,54` the cloud flag.
- **C4 Run state has two owners.** `AgentRunRecord.status` and `.node` (`Core/AgentRun.swift:39-40`); `ChatViewModel.swift:983,1108-1109,1118-1119` keep them in step by hand.
- **C5 Unused seams.** `LaunchDependencies` (`App/AppState.swift:6-21,70`, no caller passes one); `Usage.reasoning` (`Core/Agent/Usage.swift:13,21`, never set); `TelemetryCategory.mcp` (`Core/Telemetry.swift:6`); `ModelRegistry.allModels` (tests only); `AppState.swift:185-186` builds the decisions adapter twice; `AppState.swift:123-124,135-141,198-200` calls one shared `LocalResidency` once per engine.
- **C6 `App/DemoData.swift` is 1,035 lines of three jobs**: launch flags, SwiftData seeders, fake services (from line 756).
- **C7 Layering.** `TokenCountLogic`, `ContextBudget`, `RunBudgetLogic` and `CompactionLogic.window` live in `Features/Chat` but Core and Engines call them (`Core/Agent/StepPreparing.swift`, `ModelContract.swift`, `Engines/AnyRouter/AnyRouterEngine.swift:285`, `Engines/Local/Tools/LocalToolText.swift:41`, `MLXEngine.swift`).

### Engines: AnyRouter, Apple, MCP, Tools
- **E1 HTTP status and 401 handling pasted at 9 sites.** `AnyRouterEngine.swift:57,77,83-87`, `AnyRouterEngine+Decisions.swift:19-24`, `AnyRouterOCRReader.swift:69-75`, `AnyRouterWeeklyUsage.swift:37`, `RoutingPreview.swift:57`, `HubSkillsClient.swift:36`, `ArtifactsClient.swift:59`, `KeyMintClient.swift:65-69`.
- **E2 A whole engine built to set headers.** `HubSkillsClient.swift:33`, `ArtifactsClient.swift:56` build an `AnyRouterEngine` to call `applyHeaders` (`AnyRouterEngine.swift:259-266`), which reads only the config.
- **E3 "Run under a deadline, map the errors" four times.** `Engines/Tools/AgentToolHost.swift:129-141,158-169,171-187`, `Engines/MCP/MCPToolHost.swift:134-145`.
- **E4 Tests-only or unread.** `ApplePrompt.build/Built` (`ApplePrompt.swift:6-9,38-41`), `ChatChunkDecoder.isDone` and `.metadata` (`SSEParser.swift:58,60,88,125`), `ModelsResponse.skipped` (`:157,198`), `BuiltInOutput.display` (never set, `BuiltInTool.swift:34`), `MCPTool.isReadOnly` (`MCPTypes.swift:50`), `MCPToolResult.init` (`:91-95`), `ToolSidecar.local` (`ToolSidecar.swift:9`), `RoutingPreviewSource` (one conformer, `RoutingPreview.swift:14`).
- **E5 `ToolSource.auth` and `ToolSource.server.auth`** state one fact twice (`ToolSourceCatalog.swift:81,85,110-112,128-130,175-176`).
- **E6 `ToolSidecar.apply` is rewritten inline** at `Features/Chat/ChatScreen.swift:186-188`.
- **E7 Parallel optionals in `AnyRouterAuth`**: `lastError` and `lastFailureWasBusy` (`AnyRouterAuth.swift:31,33`); `renewKey` drops a failed Keychain save (`:166`).
- Kept on purpose: `OAuthClient`, `LoopbackCallback`, `PKCE` (PLAN.md CK1); cache breakpoints behind `CloudCacheMiddleware.breakpointsOn` (PLAN.md U16 waits on a live test).

### Engines: Local and Voice
- **L1 GGUF and MLX engines are twins outside decode.** `GGUFEngine.swift:25-56,213-255` and `MLXEngine.swift:18-54,146-173`: same init, same four residency forwards, same gate/detach/cancel/release skeleton; `GGUFError.modelNotInstalled` and `MLXError.modelNotInstalled` are one case twice.
- **L2 Chat template kind decided in five places.** `LlamaModel.swift:158,160,166,240,241`; `ThoughtChannelFilter` and `ThinkingSpanTagger` (`PromptBuilder.swift:104-152`) are one open/close machine twice.
- **L3 Voice downloads ride the local model manager.** `ModelDownloadManager.swift:30,230-251,289-293`, a `"voice/"` string prefix as owner (`DownloadDelegate.swift:23-34`), resume data written and never read (`:113-117`); install and verify are written twice (`VoiceModelDownloader.swift:226-233,262-279` against `LocalModelStorage.swift:151-157`, `ModelInstaller.swift:24-35`).
- **L4 Tests-only or unread.** `DeviceClass.examples/limitBytes/memory` and `MemoryLimitKind` (`Fit/DeviceClass.swift:5-63`); `GGUFEngine.promptReport/cacheKind/recordReuse/reuseReport` (`:58-92`, model-smoke only); `LocalModelStorage.diskUsageBytes/totalDiskUsageBytes`; `VoiceModelStorage.installedBytes`; `FitPlanner.pickContext`; `HFSearchResult.pipelineTag/tags`; `SystemTextToSpeech.hasOnlyBasicVoice`; `ModelLoadRecorder.hasStarted`; `LlamaModel.trainedContext`; catalog fields `platforms`, `minRAMBytes` (in no catalog file); `.preparing(Double?)` whose payload is always nil.
- **L5 `CatalogEntry.encode(to:)`** (`CatalogEntry.swift:240-274`) is 35 lines of what Swift writes itself; the catalog source is two fields that can disagree (`CatalogSettings.swift:13-19`).

### Features: Chat
- **F1 `ChatViewModel` owns six things**: the composer draft (`input`, placeholder pair, paste offer, mentions, pending attachments), thread flags mirrored from `ThreadRecord` (`:119-127,140-168,707-710`), streaming and phase, run recording (`:1054-1122`), memory, title and summary jobs (`:1293-1408`), queue gating (`:77-79`). `startStream` is one 285-line function (`:739-1024`).
- **F2 Tool names switched on in seven places.** `ToolRowLogic.swift:58-80,94-124,153-169,204-214,219-227,238-247`, `ToolSummaryLogic.swift:39-49`, `ReplyFooterLogic.swift:172-177`. `digestPhrase` must keep its bytes (they are part of later requests).
- **F3 Tests-only.** `useClipboard` and the `.clipboard` branch of `choose` (`ChatViewModel.swift:580-594`; `Composer.swift:301` never passes it); `FooterSummary.price/speed/parts/line` and `ReplyFooter.modelLabel` (`ReplyFooterLogic.swift:87-101`); `PromptSection` and `AssembledPrompt.used` (`PromptAssemblerLogic.swift:5-7,34,56-63`); `TextPacer.hasPending`.
- **F4 `isCompacting` beside `phase == .compacting`** (`ChatViewModel.swift:220,261,277,893,1281`); the newest user question is looked up five ways (`:778,863,1309,1337,1354`); `perMessageTokens = 4` twice (`PromptAssemblerLogic.swift:45`, `CompactionLogic.swift:55`).
- **F5 One-caller files.** `ChatModeLogic.swift`, `ChatHeaderLogic.swift`, `EscalationLogic.confirmTitle`. Kept: they are tested logic seams the coverage gate and plan 006 name.
- The "Enable Thinking" switch is wired: the engines read `GenerationParams.thinking`. It shows only for a model it changes (`ModelDescriptor.supportsThinking`).

### Features: models, hub, settings, shell, voice
- **M1 `ModelPickerLogic.sections` and `PickerSection` are tests-only** (`ModelPickerLogic.swift:4-104,119-134`); the live picker uses `CloudListLogic.arrange` and `PickerRow.make`.
- **M2 `ShellModel` holds five sheet flags that exclude each other** (`ShellModel.swift:15-20`), cleared by hand in four functions (`:76-128`).
- **M3 `SignInFlow` is a reducer whose results nobody reads** (`OnboardingLogic.swift:55-106`); it costs one extra `refreshSummary` (`OnboardingScreen.swift:90`).
- **M4 Dead.** `EmptyModelHubService` (`ModelHubService.swift:219-240`), `UnavailableAccountService` (`AccountService.swift:35-47`), `AccountState.signedIn(label:)` payload, `LocalModelActions.device` (`LocalModelRowActions.swift:18`), `LocalModelsLogic.Storage.freeBytes`, `PickerTab.tab(for:)`, `ExtractService.make`, `OnboardingLogic.canFinish`, `VoiceDownloadState.showsProgress`, `ReplySpeaker.isSpeaking`.
- **M5 Hub and Local Models screens repeat a row and the storage sums** (`HubScreen.swift:82-88,258-273`, `LocalModelsScreen.swift:107-117,157-166`, `HubListOptions.swift:52-56` against `StorageInventoryLogic.swift:124-127`).
- **M6 `ModelPickerSheet.cloudUnavailable` re-implements `CloudListLogic.arrange`'s filter** (`ModelPickerSheet.swift:440-448`, `CloudListLogic.swift:63-79`); `ModelRowView` (`:6-131`) belongs in its own file. The sheet is another agent's file today (plan 004): wait.
- Kept on purpose: `ModelRequirement.kinds` as an array and the kind control (plan 004 follow-ups need them).

### Features: apps, artifacts, attachments, memory, presets, threads, Design
- **A1 A custom decision and a bundled decision app are two pipelines**: three enums for the question kind (`DecisionsLogic.swift:9`, `DecisionAppsLogic.swift:9`, `DecisionQuestion.Kind`), three converters (`DecisionsLogic.swift:182-190`, `AppsLogic.swift:84-90`, `DecisionAppsLogic.swift:19-25`), two validators, and `app == nil` branches in `DecisionsStore.swift:122-127,179-183`. Stored runs encode the draft's raw values, so they must keep decoding.
- **A2 Extract and Paper repeat document loading** (`ExtractSession.swift:122-145`, `PaperSession.swift:82-116`); the security-scoped read is written four times (also `AttachmentIngest.swift:50`, `DecisionPhotoSection.swift:76`).
- **A3 "Stream a request and join the text" five times**: `TitleGenerator.swift:6-24`, `ChatSummaries.swift:24-41`, `PaperModelReader.swift:24-28`, `HeadlessChat.swift:58-70`, `CompactionLogic.swift:162`.
- **A4 Dead.** `ARPalette.onTint/secondaryText/destructive/warning/success`, `ARTheme.composerRowHeight`, `ToolRegistry.scrapeMatch` (`:150-154`), the `hasStrings` parameter of `ClipboardLaunchLogic.shouldOffer`, the `current` parameter of `ThreadListLogic.renamed`; tests-only: `ClipboardLauncher.isOffered`, `AttachmentStore.extractedText(for:)`, `AttachmentLogic.fittedSize`, `PaperLogic.canUse`, `MemoryStore.list()`, `IntegrationsStore.makeToolHost(approver:)`, `FieldSpec.hint`.
- **A5 Same fact twice.** `MemoryProfileLogic.isCloud` and `OfflineLogic.needsNetwork` (same body); `CameraAuthorization` and `CameraPermission` (`CameraLogic.swift:4-30`); saved apps and the signed-in flag are pushed from views into `DecisionsStore` (`AppsScreen.swift:34,113`).
- **A6 Views pasted per screen.** Two 88 pt photo thumbnails, three `UIImage` boxes, a model pill in three screens, the `loadTransferable` loop four times, three sheet wrappers that add a Close button (`ExtractScreen.swift:6-17`, `ArtifactsScreen.swift:4-15`, `PaperScreen.swift:19-31`), four copies of one chip (`ComposerSuggestionsRow.swift:106-168`), one Toggle binding six times (`ToolSourceScreen.swift:113-185`).

### Tests, scripts, workflows
- **T1 Dead scripts and tracked junk.** `scripts/k1-codemod.py` (530 lines, K1 is done), `scripts/coverage-preflight.py` (its gated list drifted from `coverage-gate.sh:20-31`), three tracked `.pyc` files under `scripts/__pycache__` and `scripts/tests/__pycache__`, the `Core/AuthMode.swift 0 0` baseline line.
- **T2 The Xcode, cache and XcodeGen setup is pasted into 11 workflows**; the simulator picker into four. `device-ipa.yml` repeats `ci.yml`'s `device-build` job and only runs by hand.
- **T3 Test doubles pasted per file**: 8 `ToolApproving` recorders, about 37 lock-and-array recorders, about 15 `ModelProvider` fakes around `ScriptedModel`, 27 private `rig` builders for one view model, 4 `sse`/`json` stub helpers.
- **T4 `UITests/ThemeTests.swift` cannot fail** (it only attaches screenshots; `Journeys/ThemeJourney.swift:20-45` asserts the same theme change). `scripts/tests/test_testflight_follow_up.py` runs in no workflow.
- **T5 Six "Gap" test files are sorted by coverage, not by subject** (`GateGapTests*.swift`, `FeatureGapTests.swift`, `CatalogGapTests.swift`, `CoreGapTests.swift`).

## Target shape per module

| Module | Owner of each piece of state | Target |
|---|---|---|
| Core | SwiftData owns records; `ModelRegistry` the engine list; `Agent` the one tool loop | `capabilities` is the only owner of model abilities; the run's approval lives only in `status`; four live agent steps walked in `Agent`; token and budget logic sits in `Core/Agent` |
| App | `AppState` is the one dependency root | Entry, wiring, window hooks, diagnostics; demo code split into flags, seed and fakes; no probe |
| Engines/AnyRouter | `AnyRouterAuth` sign-in state, `KeychainStore` the key, engine stateless | `AnyRouterConfig` sets headers; one `check(response)` and one 401 path; each client is build, send, decode |
| Engines/Tools, MCP | `ToolSourceCatalog` the one table; `AgentToolHost` the router | One deadline-and-error helper; `ToolSource.auth` read from its server; MCP list parsing skips bad tools |
| Engines/Local | `LocalResidency` owns weights and the gate; `CatalogService` the merged list | One stream skeleton for both engines; one `ChatTemplateKind`; one background download session with typed owners; one installer and verifier for models and voices |
| Features/Chat | today one view model | `ComposerDraft`, thread flags as one value, `ReplyWriter` for the stream, a tool host builder, run notes, and a `Phase` that includes folding; the view model keeps send, stop, regenerate; one tool look table |
| Features/models | `ModelStore` lists and prefs; `LocalModelHub` catalog and downloads; `ShellModel` navigation | `ShellModel.modal: Route?`; one list-building function for picker and Settings; one installed row |
| Features/apps | each session owns form, model pick and phase | One question model for decisions; one document loader; one `ModelRegistry.text(of:)`; shared pill, thumbnail and closable sheet |
| Tests and CI | support files own fakes | One `Recorded<T>`, `RecordingApprover`, `ScriptedProvider`, `ChatHarness`; `UITests/Support` in both UI targets; two composite actions; crons spread |

## Deletion list

Measured or counted from the files at `6162ca9`; "with tests" means the test lines that only exist for the deleted code.

| What | Lines (about) | Unit |
|---|---|---|
| Comments that restate code, history notes, commented-out code | measured after wave 0 | W0 |
| `scripts/k1-codemod.py`, `coverage-preflight.py`, three `.pyc`, baseline line | 575 text + 3 binary | W1-A |
| Label clip probe, app and test | 255 | W1-A |
| `UITests/ThemeTests.swift` | 38 | W1-A |
| Core and App unused seams (C5) | 60 | W1-B |
| Engines cloud tests-only and unread (E4, E5, E2) | 80 with tests | W1-C |
| Engines local tests-only and unread (L4, wrappers) | 150 with tests | W1-D |
| Chat tests-only (F3) and duplicates (F4 lookups, `isCloud`) | 150 with tests | W1-E |
| Models, hub, onboarding, voice dead code (M1, M3, M4) | 330 with tests | W1-F |
| Apps, memory, threads, Design dead code (A4, camera enum) | 110 with tests | W1-G |
| `AgentGraph` events that never fire (C2) | 80 with tests | W4-A |
| `CatalogEntry.encode(to:)` | 35 | W4-D |
| `device-ipa.yml` | 211 | W4-G |

## Work units

Files of one wave are disjoint. "Tests" means the test files that name the changed symbols; a worker finds them with `rg`.

**Wave 0: comments (no code change).** One worker per folder group. A script checks each diff: with comment lines and trailing comments removed, the old and new file must be the same text. Keep: the one-line reason for a custom view or a UIKit use, CI or run evidence that explains a choice, `prominent-ok:`, `MARK`, and any note about a limit of a system the app does not own.
- [x] W0-1 `Core/`, `App/`, `Design/`
- [x] W0-2 `Engines/AnyRouter`, `Engines/Apple`, `Engines/MCP`, `Engines/Tools`
- [x] W0-3 `Engines/Local`, `Engines/Voice`
- [x] W0-4 `Features/Chat`
- [x] W0-5 `Features/ModelPicker`, `Hub`, `Services`, `Settings`, `Account`, `Onboarding`, `Shell`, `Voice`
- [x] W0-6 the other `Features/` folders
- [x] W0-7 `Tests/Core`, `Tests/Engines`, `Tests/Integration` and other non-Features test folders
- [x] W0-8 `Tests/Features`
- [x] W0-9 `UITests/`

**Wave 1: delete what nothing or only a test uses.**
- [x] W1-A (1b3c085, ThemeTests in ae3ab1f; the `Core/AuthMode.swift` baseline line stays, the file exists) T1, C1, T4 first half: `scripts/k1-codemod.py`, `scripts/coverage-preflight.py`, the `.pyc` files, `scripts/coverage-baseline.txt`, `App/LabelClipProbe.swift`, `UITests/LabelClipProbeTests.swift`, `App/AnyRouterApp.swift`, `UITests/ThemeTests.swift`, `.github/workflows/verify-ui.yml` (the example text only). The `labelClipProbe` flag in `App/DemoData.swift` goes with W1-B.
- [x] W1-B (the GGUF/MLX residency forwards were kept) C5: `App/AppState.swift`, `App/DemoData.swift` (flag only), `Core/Agent/Usage.swift`, `Core/Telemetry.swift`, `Core/ModelRegistry.swift`, `Engines/Local/GGUF/GGUFEngine.swift` and `Engines/Local/MLX/MLXEngine.swift` (the residency forwards, if no other caller), tests.
- [x] W1-C E4, E5, E2, E6: `Engines/Apple/ApplePrompt.swift`, `Engines/AnyRouter/SSEParser.swift`, `ModelsResponse.swift`, `AnyRouterConfig.swift`, `AnyRouterEngine.swift`, `AnyRouterEngine+Decisions.swift`, `AnyRouterOCRReader.swift`, `HubSkillsClient.swift`, `ArtifactsClient.swift`, `RoutingPreview.swift`, `Features/ModelPicker/RouterDetailSheet.swift`, `Engines/Tools/BuiltInTool.swift`, `AgentToolHost.swift`, `ToolSourceCatalog.swift`, `ToolSidecar.swift`, `Engines/MCP/MCPTypes.swift`, tests.
- [x] W1-D L4 and the one-caller wrappers. Done. Kept, with the reason: catalog `platforms` is read by `CatalogService`; `ModelDownloadManager.cancel(_:)` and `delete(_:)` are named by `formal/LocalModelLifecycle.tla` (lines 277, 311), so removing them means changing the model; `GGUFEngine` smoke reports stay for the nightly run.
- [x] W1-E F3, F4 lookups, A5 `isCloud`: `Features/Chat/ChatViewModel.swift`, `ChatViewModel+Suggestions.swift`, `Composer.swift`, `ReplyFooterLogic.swift`, `ReplyFooterView.swift`, `PromptAssemblerLogic.swift`, `CompactionLogic.swift`, `TextPacer.swift`, `ChatScreen.swift` (the `ToolSidecar.apply` call), `Features/Memory/MemoryProfileLogic.swift`, tests.
- [x] W1-F M1, M3, M4: `Features/ModelPicker/ModelPickerLogic.swift`, `CloudListLogic.swift`, `CloudListRefresh.swift` stays, `Features/Onboarding/*`, `Features/Services/ModelHubService.swift`, `AccountService.swift`, `AnyRouterAccountAdapter.swift`, `ExtractService.swift`, `Features/Hub/LocalModelRowActions.swift`, `HubScreen.swift`, `FamilyViews.swift`, `Features/Settings/LocalModels/*`, `Features/Settings/SettingsScreen.swift`, `Features/Voice/*`, tests. Includes B9.
- [x] W1-G A4, camera enum: `Design/ARPalette.swift`, `ARTheme.swift`, `Features/Integrations/ToolRegistry.swift`, `IntegrationsStore.swift`, `Features/Clipboard/*`, `Features/Threads/ThreadListLogic.swift`, `ThreadActions.swift`, `Features/Attachments/AttachmentStore.swift`, `AttachmentLogic.swift`, `Features/Paper/PaperLogic.swift`, `Features/Memory/MemoryStore.swift`, `Features/Extract/ExtractTypes.swift`, `ExtractLogic.swift`, `Features/Camera/*`, tests.

**Wave 3: bugs.** Each fix starts with a test that fails without it.
- [x] W3-A B1, B2, B3: `Features/Chat/ChatViewModel.swift`, `ChatViewModel+Queue.swift`, `QueueLogic.swift`, tests.
- [x] W3-B B4, B5: `Features/Decisions/DecisionsStore.swift`, `DecisionRunnerScreen.swift`, `Features/Extract/ExtractSession.swift`, `ExtractScreen.swift`, tests.
- [x] W3-C B6, B7: `Engines/Local/GGUF/GGUFEngine.swift`, `LlamaModel.swift`, `Engines/Local/Catalog/CatalogService.swift`, tests. Read `.claude/skills/verify-local-model-lifecycle/SKILL.md` first.
- [x] W3-D B8: `Engines/MCP/MCPClient.swift`, `Tests/Engines/MCP/MCPClientTests.swift`.

**Wave 4: shape.** One unit per commit, CI green between units that share a module.
- [x] W4-A C2 with C4: `AgentGraph` is gone, `Agent` sets the next node itself, and `AgentRunRecord.enter` sets status and node together. Left: no production code reads `run.node` (resume and the sweep branch on `status`), so `nodeRaw` and `AgentNode` can go with a store migration the operator decides.
- [ ] W4-B C3 (blocked, needs a behavior decision): the two owners are not in step. `cloud.supportsReasoning` is also true for the `reasoning` supported parameters, `cloud.supportsVision` for a `vision` tag on a decision model, non-chat kinds carry no ability in `capabilities`, and `DemoData.cloudDescriptor` and the test helper `cloudModel` set only the cloud flags. First make `capabilityTags` carry the same facts (this changes `supportsThinking`), then switch readers, then delete the flags. `capabilities` as the one owner. `Core/CloudInfo.swift`, `Engines/AnyRouter/ModelsResponse.swift`, `Features/Attachments/AttachmentLogic.swift`, `Features/ModelPicker/ModelFilter.swift`, `PickerRow.swift`, `App/DemoData.swift`, tests. The cached model list must keep decoding.
- [ ] W4-C E1, E3, E7 (E1 and E3 done where the sites match: `AnyRouterError.requireSuccess` at 4 sites, `toolResult(for:deadline:)` at 3; the stream, decisions, hub skills, artifacts and key mint sites map errors differently and stay; E7 done: one `AnyRouterAuth.failure` value, and a renewed key the Keychain refuses is reported; the one 401 path is open): one HTTP check, one 401 path, one deadline helper, one auth failure value. The AnyRouter clients, `AgentToolHost.swift`, `MCPToolHost.swift`, `AnyRouterAuth.swift`, tests.
- [ ] W4-D L1, L2, L3, L5. L2 done for the template kind (`LlamaModel.TemplateStyle`, decided once). Not done, with the reason: L1, the two `stream()` bodies differ in seven steps and the TLA+ model pins each step inside its own `func stream(`, and the two `modelNotInstalled` errors are matched by type in `ReplyFailureLogic`; L2 filter and tagger differ on stray and repeated marker tokens; L5 `CatalogEntry.encode(to:)` leaves out empty and false fields that synthesized code would write, so stored bytes would change; L3 (voice downloads on their own session) is open and cannot be tested on the Simulator.
- [ ] W4-E F1, F2, C7. Done: `ReplyStreamLogic` (request and tool pick out of `startStream`), one newest-question lookup, memory, title and run-note jobs in `ChatViewModel+Memory/+Title/+RunNotes.swift`, F2 `ToolLook` table with the digest bytes pinned, `TokenCountLogic` in `Core/Agent`. Not done, with the reason: `isCompacting` is not `phase == .compacting` (the automatic fold runs while the phase is streaming); `ContextBudget` calls `CompactionLogic.window` and `RunBudgetLogic` uses `JSONValue` from `Engines/MCP`, so neither can move to Core yet; `ComposerDraft`, `ReplyWriter` and the queue gate as their own types are open (about 100 test references; do one per CI cycle).
- [ ] W4-F M2, M5, M6, A1, A2, A3, A6. Done: M2 `ShellModel.routeSheet`, M5 `HubModelLink` and one storage line, M6 `CloudListLogic.isListed` and `ModelRowView.swift`, A3 `ChatModel.text(for:)` at three sites, A1 one converter fewer, A6 one binding for the built-in tool toggles. Not done, with the reason: A1 the draft and app question kinds are both stored with different raw values (`rubric` and `score`) and the validators check different rules; A3 `CompactionLogic` feeds a `ReasoningSplitter`, and `PaperModelReader` belongs to the Paper agent; A2 and the rest of A6 (thumbnails, model pill, chips, sheet wrappers) sit in Paper, Artifacts and Composer files other agents own.
- [ ] W4-G (B11 crons and the Xcode pin for the nightly simulator workflows through `.github/actions/select-xcode`, and `device-ipa.yml` deleted: 2ca4ad1, 0e5aa22, ae3ab1f. Left: ci.yml and the release workflows on the action, T3, T5, C6) T2, T3, T5, B11, C6: composite actions, crons, the Xcode pin, `device-ipa.yml`, test support types, the Gap files, `DemoData` split.

## Commands you will need

No local Xcode. CI is the gate. Do not run `xcodebuild`, `swift build`, `node`, `npm`, `bun` or docker.

| Purpose | Command | Expected |
|---|---|---|
| Source rules | `bash scripts/source-check.sh` | exit 0 |
| Native ratchet | `bash scripts/native-ratchet.sh` | hits not above the baseline; `--update` after removing custom UI |
| Banned names | the grep in `.github/workflows/gitleaks.yml` | no match |
| Push | `git pull --rebase --autostash origin main && git push origin HEAD:main` | pushed |
| Watch | `gh run list --workflow CI --branch main -L 1`, then `gh run watch <id> --interval 120` | success |
| Failure | `gh run view <id> --log-failed` | fix forward, new commit |

## Rules that broke main before

Every SwiftUI file keeps `import SwiftUI`. A Swift Testing suite that calls main-actor code is `@MainActor`. A
`#expect` comment is a literal or `Comment(rawValue:)`. Swift file names are unique per target. Logic and view-model
files stay at 100% line coverage, and each `?? x` counts as a line. A `@Model` property is never removed without a
check of the store fixtures (`Tests/Core/*FixtureTests.swift`).

## STOP conditions

- A deletion needs a symbol that has a caller the plan did not list: keep the symbol and report it.
- A change would alter stored JSON, a SwiftData field, a request body or the tool digest bytes, and the unit does not say how old data keeps reading.
- A file of the unit was changed on main in the last hour by someone else.
- The fix for a red CI run would touch a file outside the unit.

## Open questions (operator)

- B10: remove `workspace_eval`, or keep it and run the script on a thread the deadline can leave behind?
- `ToolPermissionStore` still deletes the old "always allow" key at launch (`Engines/MCP/MCPToolHost.swift:26,31`), and `AppSettings.migrateNewChatDelay` (`AppSettings.swift:57-63`) moves an old default. Both can go once no installed build is older than the change.
- The `-ARAnchorProbe` overlay in `Features/Chat/ChatScreen.swift` (about 50 lines) serves only `UITests/ScrollJumpTests.swift` failure text. It stays while PLAN.md Q11 (scroll to bottom) is open.

## GitHub issues at planning time

- #83 (suggested questions on the launcher do not respond): another agent's commits `9f87432` and `6162ca9` add tap tests for every launcher row; not touched here.
- #82 (TestFlight crash): waits for Apple to publish the crash log.
- #80 (v0.1.8 upload failed): fixed in `47c564b`, ships with release 0.1.9, which the manager merges.
