import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var appState
    @State private var shell = ShellModel(selectedThreadID: DemoData.initialThreadID)
    @State private var showsOnboarding = false
    @State private var storeNote = StoreOpening.takeNote()
    @Environment(\.scenePhase) private var scenePhase
    /// This window's id for the memory monitor, which unloads only when every window is in the background.
    @State private var sceneID = UUID()
    /// The cold-launch check has run. Until then the first "active" is the launch itself, not a return.
    @State private var launchHandled = false

    var body: some View {
        AppShell()
            // The one tint, pinned here: left to the default, SwiftUI resolved it from UIKit's tint, and in a chat
            // with a photo or file card (quickLookPreview, fullScreenCover) the composer button turned system blue.
            .tint(ARPalette.tint)
            .sensoryFeedback(.success, trigger: appState.hub.finishedDownloads)
            .overlay { VoiceReadyBanner() }
            .overlay { HeldVisitBanner() }
            // The banner opens the hub, so it has to be inside the shell. An overlay
            // placed after `.environment` is not a descendant of that environment.
            .environment(shell)
            .focusedSceneValue(\.shell, shell)
            .environment(appState.settings)
            .environment(appState.models)
            .purchaseLinksFromStorefront()
            .transformEnvironment(\.horizontalSizeClass) { if let forced = Self.forcedSizeClass { $0 = forced } }
            .onChange(of: appState.settings.appearance, initial: true) { _, appearance in
                WindowAppearance.apply(appearance)
            }
            .onChange(of: scenePhase) { _, phase in
                appState.memory.scene(sceneID, inBackground: phase == .background)
                OpenChatsStore.shared.window(sceneID, isActive: phase == .active)
                if phase == .background { appState.settings.lastBackgroundedAt = .now }
                if phase == .active, launchHandled { openNewChatAfterTimeAway() }
                if CloudListRefresh.shouldRefresh(
                    phase: phase, launchHandled: launchHandled, signedIn: appState.account.state.isSignedIn
                ) {
                    Task { await appState.models.refresh() }
                }
                if phase == .active, launchHandled { Task { await appState.agents.syncIfDue() } }
                // A scene connected after launch has no override or tap recognizer yet.
                if phase == .active {
                    WindowAppearance.apply(appState.settings.appearance)
                    KeyboardDismissal.install()
                    MacWindow.configure()
                    pickUpShare()
                }
            }
            .onAppear {
                KeyboardDismissal.install()
                MacWindow.configure()
            }
            .onDisappear {
                appState.memory.sceneClosed(sceneID)
                OpenChatsStore.shared.window(sceneID, isActive: nil)
            }
            .fullScreenCover(isPresented: $showsOnboarding) {
                OnboardingScreen {
                    appState.settings.hasOnboarded = true
                    showsOnboarding = false
                }
                .environment(appState)
                .environment(appState.models)
            }
            .onAppear {
                showsOnboarding = !appState.settings.hasOnboarded
                pickUpShare()
            }
            // The share extension opens `anyrouter://share` (a share waits in the App Group) or `anyrouter://ask?...`.
            .onOpenURL { url in
                if let request = ShareImportLogic.request(for: url, presets: appState.presets) {
                    InboundChatMailbox.shared.post(request)
                } else if url.host == "share" {
                    pickUpShare()
                } else {
                    VisitOpener(shell: shell).tell(String(localized: "Nothing to open"),
                                                   String(localized: "This link has no text, or it needs a newer version of AnyRouter."))
                }
            }
            .onChange(of: InboundChatMailbox.shared.pending?.id, initial: true) {
                guard let request = InboundChatMailbox.shared.take() else { return }
                // The first-launch pages stay up; the chat waits under them.
                if showsOnboarding { shell.start(request) } else { VisitOpener(shell: shell).open(.request(request)) }
            }
            .alert("Chat history", isPresented: Binding(get: { storeNote != nil }, set: { if !$0 { storeNote = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(storeNote ?? "")
            }
            .alert("Help improve AnyRouter?", isPresented: Bindable(appState.settings).isAskingDiagnostics) {
                Button("Share") { appState.settings.answerDiagnostics(share: true) }
                Button("Not now", role: .cancel) { appState.settings.answerDiagnostics(share: false) }
            } message: {
                Text("Share anonymous crash reports and timings. No messages, keys or emails.")
            }
            .task {
                // The launch itself is not a return: AppShell's restore applies the time away on a cold launch.
                launchHandled = true
                if !DemoData.isEnabled {
                    appState.network.start()
                    appState.clipboard.startWatching()
                }
                let watchdog = MainThreadWatchdog.shared
                watchdog.mark("launch: local models")
                await appState.hub.reload()
                watchdog.mark("launch: model list")
                await appState.models.refresh()
                watchdog.mark("launch: shared catalog")
                await appState.hub.refreshCatalog()
                watchdog.mark("idle")
                // Its own task: a slow network must not hold back the model.
                Task { await appState.agents.syncIfDue() }
                await warmSelectedModel()
            }
            .modifier(AgentWork(app: appState, shell: shell))
            .modifier(WaitingChats())
    }
}

/// Runs what is due while the app is open, and opens the chat of a tapped notification.
private struct AgentWork: ViewModifier {
    private struct Tap: Equatable {
        var agentID: String?
        var isActive: Bool
    }

    let app: AppState
    let shell: ShellModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { app.agentWakeUps?.replan() }
            }
            .task(id: scenePhase) {
                if scenePhase == .active { await app.agentWakeUps?.runWhileOpen() }
            }
            // A task, so it comes after the chat that a launch or a return after a long time opens.
            .task(id: Tap(agentID: AgentNoteMailbox.shared.agentID, isActive: scenePhase == .active)) {
                guard let agentID = AgentNoteMailbox.shared.take(isActive: scenePhase == .active) else { return }
                let opener = VisitOpener(shell: shell)
                do {
                    let threadID = try app.agents.openThread(for: agentID)
                    opener.open(.chat(id: threadID, title: app.agents.agent(agentID)?.name ?? ""))
                } catch {
                    opener.tell(String(localized: "The chat did not open"), error.localizedDescription)
                }
            }
    }
}

extension RootView {
    private func openNewChatAfterTimeAway() {
        let settings = appState.settings
        shell.returned(backgroundedAt: settings.lastBackgroundedAt, now: .now, delay: settings.newChatDelay)
        settings.lastBackgroundedAt = nil
    }

    /// A share the extension left in the App Group opens a fresh chat. Builds without the App Group have no inbox.
    private func pickUpShare() {
        guard !DemoData.isEnabled, let inbox = ShareInbox.appGroup() else { return }
        ShareImportLogic.pickUp(
            inbox: inbox, presets: appState.presets, mailbox: .shared,
            workDirectory: FileManager.default.temporaryDirectory.appending(path: "ShareImport", directoryHint: .isDirectory))
    }

    /// `-ARSizeClass compact|regular` with demo data: forces the size class. Split View and Slide Over cannot be scripted,
    /// so the UI tests use this to check that a compact iPad window takes the iPhone layout.
    private static var forcedSizeClass: UserInterfaceSizeClass? {
        guard DemoData.isEnabled else { return nil }
        switch UserDefaults.standard.string(forKey: "ARSizeClass") {
        case "compact": return .compact
        case "regular": return .regular
        default: return nil
        }
    }

    /// After the first frame: load the chosen local model in the background, but only one that runs well here, so a
    /// model that is too big for the device is never loaded just to be ready.
    private func warmSelectedModel() async {
        guard let model = appState.models.selected, model.source == .gguf,
              appState.hub.catalog.first(where: { $0.id == model.id })?.fitDetail?.verdict == .fits
        else { return }
        let warm = appState.warmUp
        await Task.detached(priority: .utility) { await warm(model) }.value
    }
}

#Preview {
    RootView()
        .environment(AppState())
        .modelContainer(for: [ThreadRecord.self, MessageRecord.self], inMemory: true)
}
