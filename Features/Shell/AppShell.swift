import SwiftData
import SwiftUI

struct AppShell: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @SceneStorage("shell.selectedThread") private var storedThread = ""

    private var isRegular: Bool { sizeClass == .regular }

    var body: some View {
        Group {
            if isRegular { PadShell() } else { PhoneShell() }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        // Form and page sizes only apply in a regular-width window. On iPhone and in a compact iPad window these are the usual sheets.
        .sheet(isPresented: Bindable(shell).isSettingsPresented) { SettingsScreen().presentationSizing(.form) }
        .sheet(isPresented: Bindable(shell).isAgentsPresented) { AgentsSheet().presentationSizing(.page) }
        .sheet(isPresented: Bindable(shell).isAppsPresented) { AppsSheet().presentationSizing(.page) }
        .sheet(isPresented: Bindable(shell).isExtractPresented) { ExtractSheet().presentationSizing(.page) }
        .sheet(isPresented: Bindable(shell).isArtifactsPresented) { ArtifactsSheet().presentationSizing(.page) }
        .sheet(isPresented: Bindable(shell).isPaperPresented) { PaperSheet().presentationSizing(.page) }
        .onChange(of: isRegular, initial: true) { shell.layoutChanged(isRegular: isRegular) }
        .onAppear { restoreSelection() }
        .onChange(of: shell.selectedThreadID) { _, id in storedThread = id?.uuidString ?? "" }
        // Another window can start Everything again.
        .onChange(of: shell.everythingID) { _, id in settings.everythingID = id }
        .onChange(of: settings.everythingID) { _, id in if let id { shell.everythingID = id } }
    }

    /// Reopens the thread this scene showed before it was closed, unless the app was away longer than
    /// "Start a new chat after". The time away is read here, in the same step as the restore: a separate launch check
    /// could run first, forget the time away, and then this restore reopened the old thread.
    private func restoreSelection() {
        if let id = settings.everythingID { shell.everythingID = id } else { settings.everythingID = shell.everythingID }
        shell.launched(restoring: storedThreadIfItExists(), backgroundedAt: settings.lastBackgroundedAt,
                       now: .now, delay: settings.newChatDelay)
        settings.lastBackgroundedAt = nil
    }

    private func storedThreadIfItExists() -> UUID? {
        guard let id = UUID(uuidString: storedThread) else { return nil }
        var descriptor = FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0 ? id : nil
    }
}

/// The regular-width root: the sidebar beside the chat or an area. The areas stay out of sheets there; only what is
/// opened from a chat comes up over it.
private struct PadShell: View {
    @Environment(ShellModel.self) private var shell

    @State private var visibility = NavigationSplitViewVisibility.automatic
    @State private var isNarrow = false

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            ThreadSidebar()
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 400)
        } detail: {
            Detail()
        }
        // With the safe area, or the keyboard would make an upright window look wide.
        .onGeometryChange(for: Bool.self) {
            let insets = $0.safeAreaInsets
            return PadLayoutLogic.isNarrow(CGSize(
                width: $0.size.width + insets.leading + insets.trailing, height: $0.size.height + insets.top + insets.bottom))
        } action: { isNarrow = $0 }
        // A toggle made in one shape of window is not carried into the other: turning the iPad gives the default back.
        .onChange(of: isNarrow) { visibility = isNarrow ? .detailOnly : .automatic }
        // In a narrow window the sidebar is over the chat, so a pick closes it.
        .onChange(of: shell.pickCount) { if isNarrow { visibility = .detailOnly } }
        .onChange(of: shell.sidebarOpenRequest) {
            withAnimation { visibility = .all } completion: { shell.isSearchPresented = true }
        }
        .onChange(of: shell.sidebarToggleRequest) {
            let showing = visibility == .all || visibility == .doubleColumn || (visibility == .automatic && !isNarrow)
            visibility = showing ? .detailOnly : .all
        }
        // A search in a hidden sidebar would hold back the next Find Chats.
        .onChange(of: visibility) { if visibility == .detailOnly { shell.isSearchPresented = false } }
    }
}

/// The compact root: Chat, Tasks, Make and Running along the bottom. The menu button of Chat moves it aside for the channels.
private struct PhoneShell: View {
    @Environment(ShellModel.self) private var shell
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0

    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.92) }

    var body: some View {
        let isOpen = shell.isPanelOpen
        let panel = ChannelPanelLogic.width(in: width)
        // By hand: the system has no panel beside a tab bar. `NavigationSplitView` on iPhone pushes the chat over its list,
        // and the chat has to be the first thing there.
        ZStack(alignment: .leading) {
            if isOpen {
                ChannelPanel()
                    .frame(width: panel)
                    .transition(reduceMotion ? .identity : .move(edge: .leading).animation(motion))
            }
            tabs
                .accessibilityHidden(isOpen)
                .overlay(alignment: .leading) { if isOpen { closeButton.frame(width: max(0, width - panel)) } }
                // Only the offset moves: an animation around the tabs would also animate the chat that a pick opens.
                .animation(motion) { $0.offset(x: isOpen ? panel : 0) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: shell.sidebarToggleRequest) { shell.isPanelOpen.toggle() }
        .onChange(of: shell.sidebarOpenRequest) {
            guard !shell.isPanelOpen else { return shell.isSearchPresented = true }
            withAnimation(motion) { shell.isPanelOpen = true } completion: { shell.isSearchPresented = true }
        }
        .task(id: app.account.state) {
            if app.account.state.isSignedIn, app.account.summary == nil { await app.account.refreshSummary() }
        }
    }

    private var tabs: some View {
        TabView(selection: Bindable(shell).selectedTab) {
            Tab(RootTab.chats.title, systemImage: RootTab.chats.systemImage, value: RootTab.chats) {
                NavigationStack { ChatDestination() }
            }
            if AgentsEntry.isShown {
                Tab(RootTab.tasks.title, systemImage: RootTab.tasks.systemImage, value: RootTab.tasks) { TasksTab() }
                    .badge(app.agents.tasksThatNeedTheUser)
            }
            Tab(RootTab.make.title, systemImage: RootTab.make.systemImage, value: RootTab.make) { MakeTab() }
            Tab(RootTab.running.title, systemImage: RootTab.running.systemImage, value: RootTab.running) {
                NavigationStack { RunningScreen() }
            }
        }
    }

    /// The edge of the screen that stays in sight.
    private var closeButton: some View {
        Button { shell.isPanelOpen = false } label: { Color.primary.opacity(0.08).ignoresSafeArea().contentShape(.rect) }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close channels")
            .accessibilityIdentifier("panel.close")
    }
}

/// The page that opens from the list of chats.
enum ChatRoute: Hashable { case archived }

/// The Make tab: everything the chats and bots made, on this device and on AnyRouter.
private struct MakeTab: View {
    @Environment(ShellModel.self) private var shell

    private var path: Binding<[DetailRoute]> {
        Binding(get: { shell.artifactPath.map(DetailRoute.artifact) }, set: { shell.artifactPath = $0.compactMap(\.artifactItem) })
    }

    var body: some View {
        NavigationStack(path: path) {
            ArtifactsScreen(title: "Make")
                .scrollDismissesKeyboard(.interactively)
                .safeAreaBar(edge: .bottom, spacing: 0) { MakeField() }
                .navigationDestination(for: DetailRoute.self) { destination in
                    if let item = destination.artifactItem { ArtifactPage(item: item) }
                }
        }
    }
}

/// Starts a chat with the words, whose answer makes the artifact.
private struct MakeField: View {
    @Environment(ShellModel.self) private var shell
    @State private var text = ""

    var body: some View {
        TaskField(text: $text, prompt: "Describe what to make", canSend: true) {
            shell.start(InboundChat(text: text, sendNow: true))
            text = ""
        } accessory: {
            EmptyView()
        }
    }
}

/// The column beside the sidebar. One stack for the chat and every area, whose root and pages follow the area: with a stack
/// for each, the column handed the pages of the one that left to the next.
private struct Detail: View {
    @Environment(ShellModel.self) private var shell
    @State private var botForms = BotForms()
    @State private var showsRecentDecisions = false

    var body: some View {
        NavigationStack(path: Bindable(shell).detailPath) {
            root.navigationDestination(for: DetailRoute.self) { page($0) }
        }
        .modifier(BotFormSheets(forms: $botForms, isOpen: shell.padArea == .bots))
        .modifier(AppsWork(apps: shell.openApps, showsRecent: $showsRecentDecisions, isOpen: shell.padArea == .apps))
    }

    @ViewBuilder private var root: some View {
        switch shell.padArea {
        case .bots: AgentsScreen(forms: $botForms)
        case .tasks: TasksScreen()
        case .running: RunningScreen()
        case .apps: AppsScreen(showsRecent: $showsRecentDecisions) { shell.openApps.path.append($0) }
        case .artifacts: ArtifactsScreen()
        case nil: ChatDestination()
        }
    }

    @ViewBuilder private func page(_ route: DetailRoute) -> some View {
        switch route {
        case .bots(let route): BotsPage(route: route, forms: $botForms)
        case .task(let id): TaskScreen(id: id).id(id)
        case .apps(let route): AppsPage(route: route, apps: shell.openApps, showsRecent: $showsRecentDecisions)
        case .artifact(let item): ArtifactPage(item: item)
        }
    }
}

struct ChatDestination: View {
    var body: some View {
        // A bar under the navigation bar. An inset draws in the bar's space and covers the menu, the title and the model.
        ChatScreen()
            .safeAreaBar(edge: .top, spacing: 0) { DownloadProgressBanner() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chat.detail")
    }
}
