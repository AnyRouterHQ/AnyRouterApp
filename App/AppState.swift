import Observation
import UIKit

/// The pieces of launch that touch the Keychain, the network SDKs or UserDefaults, injectable so a test can
/// prove none of them does blocking work inside `AppState.init`.
struct LaunchDependencies {
    var tokenStore: any AuthTokenStore = LaunchDependencies.defaultTokenStore()
    /// Remembers the sign-in state between launches, so the UI can show it before the Keychain answers.
    var hints: UserDefaults = .standard
    var makeTelemetry: @MainActor () -> any Telemetry = { Diagnostics.makeTelemetry() }
}

extension LaunchDependencies {
    /// The Keychain, except in a Debug UI end-to-end run that passes `-ARTestAPIKey`.
    static func defaultTokenStore() -> any AuthTokenStore {
        #if DEBUG
        if let injected = E2ETokenStore.fromLaunchArguments() { return injected }
        #endif
        return KeychainStore()
    }
}

@MainActor @Observable
final class AppState {
    /// The one app state of the process. The scene uses it, and so do App Intents that run without a window.
    static let shared = AppState()

    let registry = ModelRegistry()
    let settings: AppSettings
    let presets = PresetStore()
    let models: ModelStore
    let account: any AccountService
    let hub: any ModelHubService
    let memory: MemoryMonitor
    /// Loads a local model's weights ahead of the first message. Called after launch, never before the first frame.
    let warmUp: @Sendable (ModelDescriptor) async -> Void
    let integrations: IntegrationsStore
    let tools: ToolRegistry
    let toolApprovals = ToolApprovalCenter()
    /// Voice engines, voice models and their settings, and the one dictation session (there is one microphone).
    let voice: VoiceHub
    let dictation = DictationController()
    let speaker = ReplySpeaker()
    /// Decides when the chat offers text copied in another app. Demo runs never see the real pasteboard.
    let clipboard = ClipboardLauncher(probe: DemoData.pasteboard)
    let network = NetworkStatus()
    let decisions: DecisionsStore
    /// The user's persistent agents. `AnyRouterApp` attaches the data store once it is open.
    let agents: AgentStore
    /// Runs the agents by themselves. Nil with demo data, where nothing runs.
    @ObservationIgnored private(set) var agentRunner: AgentRunner?
    /// Runs what the user asks in channels. Nil while channels are not shown.
    @ObservationIgnored private(set) var channelRunner: ChannelRunner?
    /// Starts due agents and plans their notifications. Nil with demo data, and while agents are not shown.
    @ObservationIgnored private(set) var agentWakeUps: AgentWakeUps?
    /// The cloud image reader for Extract, given a file name; nil while signed out. Never handed to a tool.
    @ObservationIgnored var cloudOCR: (String?) -> (any ImageTextReading)? = { _ in nil }
    /// The sign-in key, read only by the Skills page to sync the user's hub skills. Never handed to a model or a tool.
    @ObservationIgnored private(set) var tokens: (any TokenStoring)?
    /// Lists the signed-in user's artifacts on AnyRouter for the Artifacts screen. Never handed to a model or a tool.
    @ObservationIgnored var listArtifacts: @Sendable () async throws -> [RemoteArtifact] = { throw AnyRouterError.signedOut }
    /// Publishes one device artifact to AnyRouter as a private page, after the user said yes in the viewer. Never handed
    /// to a model or a tool.
    /// The address where AnyRouter's viewer draws one of the user's artifacts, for the web view of the Artifacts screens.
    /// Never handed to a model or a tool.
    @ObservationIgnored var loadArtifactPreview: @Sendable (String) async throws -> URL = { _ in throw AnyRouterError.signedOut }
    /// Sends a report on one assistant reply to AnyRouter (App Review 1.2). Never handed to a model or a tool.
    @ObservationIgnored var reportReply: @Sendable (ReplyReport) async throws -> Void = { _ in throw AnyRouterError.signedOut }
    /// Deletes the signed-in account on the server. The Account card signs out on the device after it returns.
    @ObservationIgnored var deleteAccount: @Sendable () async throws -> Void = { throw AnyRouterError.signedOut }
    @ObservationIgnored var publishArtifact: @Sendable (ArtifactUpload) async throws -> PublishedArtifact = { _ in
        throw AnyRouterError.signedOut
    }
    /// The one reporting door. Views and engines call this, never a vendor SDK.
    let telemetry: any Telemetry
    let diagnostics = DiagnosticsStore()
    @ObservationIgnored private var metricKit: MetricKitReporter?

    init(dependencies: LaunchDependencies = LaunchDependencies()) {
        // First, so a stall anywhere in launch is recorded (Settings > Diagnostics).
        MainThreadWatchdog.shared.start()
        let launchSignpost = Perf.signposter.beginInterval("launch.appstate")
        defer { Perf.signposter.endInterval("launch.appstate", launchSignpost) }
        let tokenStore = dependencies.tokenStore
        if DemoData.isEnabled {
            if !DemoData.keepsStore { ChatDraftStore.shared.removeAll() }
        } else {
            Task.detached { AttachmentStore.shared.purgePending { ChatDraftStore.shared.attachmentPaths } }
        }
        let integrations = IntegrationsStore(anyRouterToken: { tokenStore.token() })
        self.integrations = integrations
        tokens = tokenStore
        tools = ToolRegistry(
            integrations: integrations,
            builtIns: ToolRegistry.standardBuiltIns() + AlarmTools(scheduler: AlarmKitScheduler(), log: DeviceAlarmLog()).all
                + [FindPhotosTool(library: PhotoKitLibrary()), FindFilesTool()],
            publicSources: ToolSourceCatalog.publicSources,
            permissions: DevicePermissionBroker(system: SystemDevicePermissions()))
        if DemoData.isEnabled {
            telemetry = NoopTelemetry()
            let demo = DemoData.install(registry: registry)
            settings = demo.settings
            registry.refusal = { [settings] in settings.cloudRefusal(for: $0) }
            models = demo.models
            account = demo.account
            hub = demo.hub
            voice = DemoData.voiceHub()
            memory = MemoryMonitor.inert()
            warmUp = { _ in }
            demo.models.catalogSource = DemoCatalogSource()
            decisions = DecisionsStore(service: ConsentedDecisions(base: DemoDecisionsService(), settings: settings), models: demo.models)
            agents = AgentStore()
            agents.isSignedIn = { demo.account.state.isSignedIn }
            listArtifacts = { DemoData.remoteArtifacts() }
            publishArtifact = { _ in DemoData.publishedArtifact }
            reportReply = { _ in }
            deleteAccount = {}
            loadArtifactPreview = { DemoData.artifactPreviewURL($0) }
            // Channels and tasks work with the demo models. A bot by itself stays off, so nothing starts on the pages of the bots.
            let runner = AgentRunner(
                store: agents, registry: registry, settings: settings, models: models,
                toolHost: { [tools] in tools.makeHost(approver: $0.approver ?? UnattendedApprover(), context: $0) },
                isOnline: { true })
            agents.taskRunner = runner
            channelRunner = ChannelRunner(runner: runner, approver: toolApprovals)
            return
        }
        let telemetry = dependencies.makeTelemetry()
        self.telemetry = telemetry
        settings = AppSettings()
        registry.refusal = { [settings] in settings.cloudRefusal(for: $0) }
        let modelStore = ModelStore(
            registry: registry, telemetry: telemetry, usage: AnyRouterWeeklyUsage(),
            onLoadFailure: { [diagnostics] source, message in
                _ = try? diagnostics.saveModelListFailure(source: source.rawValue, message: message)
            })
        models = modelStore
        let enginesSignpost = Perf.signposter.beginInterval("launch.engines")
        // One gate and one loaded model for both local engines: a phone has room for one of each.
        let residency = LocalResidency(telemetry: telemetry)
        let onDeviceTools: @Sendable () -> Bool = { AppSettings.onDeviceToolsOn() }
        let gguf = GGUFEngine(telemetry: telemetry, residency: residency, loadLog: diagnostics, isToolsEnabled: onDeviceTools)
        let mlx = MLXEngine(telemetry: telemetry, residency: residency, isToolsEnabled: onDeviceTools)
        registry.register(AppleFoundationEngine())
        registry.register(gguf)
        registry.register(mlx)
        Perf.signposter.endInterval("launch.engines", enginesSignpost)
        // A loaded model is several GB; hand it back when the system is short on memory.
        // A running generation keeps its own reference, so this never cuts a reply short.
        _ = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            Task {
                await gguf.unload()
                await mlx.unload()
            }
        }
        warmUp = { model in
            if model.source == .gguf { await gguf.warm(model: model) }
        }
        memory = MemoryMonitor(
            read: {
                let snapshot = MemorySnapshot.read()
                return MemoryReadout(footprintBytes: snapshot.footprintBytes, availableBytes: snapshot.availableBytes)
            },
            loaded: {
                if let id = await gguf.loadedModelID() { return id }
                return await mlx.loadedModelID()
            },
            unload: {
                await gguf.unload()
                await mlx.unload()
            },
            diagnostics: {
                let snapshot = MemorySnapshot.read()
                let signed = MemoryEntitlement.kernelEntitlementsForThisApp()
                let memory = DeviceMemory.current(mappable: true)
                // Every installed local model, and the experimental ones (Inkling 2 Mini) even before a download: the line
                // names the fit rule that doubts a model, so a screenshot shows which guess is wrong.
                let installed = Set(LocalModelStorage().installedManifests().map(\.entryID))
                let checked = ((try? BundledCatalog.load())?.models ?? [])
                    .filter { installed.contains($0.id) || $0.badges.contains(.experimental) }
                return MemoryDiagnostics(
                    footprintBytes: snapshot.footprintBytes, availableBytes: snapshot.availableBytes,
                    physicalBytes: snapshot.physicalBytes, budgetBytes: snapshot.deviceMemory.budgetBytes,
                    limitBytes: snapshot.processLimitBytes, entitlementSigned: signed?.increasedMemory,
                    extendedAddressingSigned: signed?.extendedAddressing, mappableBytes: memory.mappableBytes,
                    modelChecks: checked.compactMap { entry in
                        entry.memoryProfile.map {
                            MemoryDiagnostics.ModelCheck(
                                name: entry.title + (installed.contains(entry.id) ? " · installed" : ""),
                                verdict: SettingsLogic.fitVerdict(FitPlanner.estimate($0, memory: memory), memory: memory))
                        }
                    })
            })
        // The Keychain is read off the main thread after launch; the first frame shows the remembered state.
        let authSignpost = Perf.signposter.beginInterval("launch.auth")
        let signer = ClerkSigner(
            clerk: ClerkSessionAdapter(), keys: KeyMintClient(deviceName: UIDevice.current.name), store: tokenStore)
        let auth = AnyRouterAuth(store: tokenStore, client: signer, restore: .deferred, hints: dependencies.hints)
        Perf.signposter.endInterval("launch.auth", authSignpost)
        let accountAdapter = AnyRouterAccountAdapter(auth: auth, telemetry: telemetry, cache: dependencies.hints)
        let agentStore = AgentStore(
            client: AgentInstancesClient(sessionToken: { try await signer.sessionToken() }), tokens: tokenStore,
            hints: dependencies.hints)
        agentStore.isSignedIn = { auth.isSignedIn }
        agents = agentStore
        auth.onSignedInChange = { [integrations, accountAdapter, modelStore, agentStore] signedIn in
            OpenChatsStore.shared.accountChanged()
            agentStore.accountChanged(signedIn: signedIn)
            _ = integrations.accountChanged(signedIn: signedIn)
            if !signedIn {
                accountAdapter.forgetSignedInData()
                modelStore.forgetCloudList()
            }
        }
        // The cloud list is what one account may use, so another one starts from its own.
        accountAdapter.onAccountChange = { [modelStore] in
            modelStore.forgetCloudList()
            Task { await modelStore.refresh() }
        }
        if auth.isSignedIn { _ = integrations.accountChanged(signedIn: true) }
        let anyRouter = auth.makeEngine(catalog: ModelCatalogCache(file: ModelCatalogCache.standardFile))
        registry.register(anyRouter)
        modelStore.catalogSource = anyRouter
        modelStore.showSavedCloudList()
        let decisionsService = ConsentedDecisions(base: AnyRouterDecisionsAdapter(engine: anyRouter), settings: settings)
        decisions = DecisionsStore(service: decisionsService, models: modelStore)
        tools.decisions = decisionsService
        cloudOCR = { AnyRouterOCRReader(engine: anyRouter, filename: $0) }
        listArtifacts = { try await ArtifactsClient().list(tokens: tokenStore) }
        publishArtifact = { try await ArtifactsClient().publish($0, tokens: tokenStore) }
        let accountClient = AccountClient(sessionToken: { try await signer.sessionToken() })
        reportReply = { try await accountClient.report($0, tokens: tokenStore) }
        deleteAccount = { try await accountClient.deleteAccount(tokens: tokenStore) }
        loadArtifactPreview = { try await ArtifactPreviewLoader().load($0, tokens: tokenStore) }
        account = accountAdapter
        let hubSignpost = Perf.signposter.beginInterval("launch.hub")
        // Voice models download on the same background session as chat models, so they finish while the app is away.
        let downloads = ModelDownloadManager(telemetry: telemetry)
        voice = VoiceHub(
            downloader: VoiceModelDownloader(transport: BackgroundVoiceTransport(manager: downloads)),
            notifier: SystemReadyNotifier(), isAppActive: { UIApplication.shared.applicationState == .active })
        hub = LocalModelHub(
            downloads: downloads,
            unloadModel: { id in
                await gguf.unload(modelID: id)
                await mlx.unload(modelID: id)
            })
        Perf.signposter.endInterval("launch.hub", hubSignpost)
        let reporter = MetricKitReporter(store: diagnostics, telemetry: telemetry)
        reporter.start()
        metricKit = reporter
        // A downloaded speech engine is built on first use, so registering it costs nothing at launch.
        voice.register(
            speechToText: { model, folder in WhisperKitSpeechToText.installed(model: model, folder: folder) }, for: .whisperKit)
        voice.register(
            speechToText: { model, folder in TinyASRSpeechToText.installed(model: model, folder: folder) }, for: .tinyASR)
        voice.register(
            textToSpeech: { model, folder in TTSKitTextToSpeech.installed(model: model, folder: folder) }, for: .ttsKit)
        let runner = AgentRunner(
            store: agentStore, registry: registry, settings: settings, models: modelStore,
            toolHost: { [tools] in tools.makeHost(approver: $0.approver ?? UnattendedApprover(), context: $0) },
            skipsToolsOffline: { [tools] in tools.skipsOffline($0) },
            missingTools: { [tools] in await tools.missingTools(of: $0, within: $1) },
            isOnline: { [network] in await network.currentlyOnline() })
        agentRunner = runner
        runner.watchApp()
        if ChannelsEntry.isShown {
            let channels = ChannelRunner(runner: runner, approver: toolApprovals)
            channels.watchApp()
            channelRunner = channels
        }
        agentStore.taskRunner = runner
        agentStore.startRun = { [weak runner] id in _ = try await runner?.start(id) }
        if AgentsEntry.isShown {
            agentWakeUps = AgentWakeUps(
                store: agentStore, runner: runner, models: modelStore, notifier: SystemAgentNotifier(),
                scheduler: AgentBackgroundScheduler())
        }
        // Takes up a voice download the system kept running (or finished) while the app was gone.
        Task { [voice] in voice.restoreDownloads() }
        telemetry.track(.appOpen)
    }
}
