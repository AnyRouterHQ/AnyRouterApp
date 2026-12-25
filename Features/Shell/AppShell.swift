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
    }

    /// Reopens the thread this scene showed before it was closed, unless the app was away longer than
    /// "Start a new chat after". The time away is read here, in the same step as the restore: a separate launch check
    /// could run first, forget the time away, and then this restore reopened the old thread.
    private func restoreSelection() {
        shell.agentOfChat = { [context] in Self.agentID(ofChat: $0, in: context) }
        // Whichever comes first, this or `onChange`: a bot's chat has to know whether there is a Bots tab.
        shell.layoutChanged(isRegular: isRegular)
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

    private static func agentID(ofChat id: UUID, in context: ModelContext) -> String? {
        var descriptor = FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return AgentsEntry.isShown ? (try? context.fetch(descriptor))?.first?.agentID : nil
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

/// The compact root: tabs, as in Messages and Settings. A chat hides the tab bar and Back returns to the list.
private struct PhoneShell: View {
    @Environment(ShellModel.self) private var shell
    @Environment(AppState.self) private var app
    /// Nil shows the gear.
    @State private var accountIcon: UIImage?

    var body: some View {
        TabView(selection: Bindable(shell).selectedTab) {
            Tab(RootTab.chats.title, systemImage: RootTab.chats.systemImage, value: RootTab.chats) { ChatsTab() }
            if AgentsEntry.isShown {
                Tab(RootTab.bots.title, systemImage: RootTab.bots.systemImage, value: RootTab.bots) { AgentsSheet(isTab: true) }
                    .badge(app.agents.waitingCountWithChannels)
            }
            Tab(RootTab.apps.title, systemImage: RootTab.apps.systemImage, value: RootTab.apps) { AppsSheet(isTab: true) }
            if AgentsEntry.isShown {
                Tab(RootTab.tasks.title, systemImage: RootTab.tasks.systemImage, value: RootTab.tasks) { TasksTab() }
                    .badge(app.agents.tasksThatNeedTheUser)
            }
            Tab(value: RootTab.settings) {
                SettingsScreen(showsClose: false)
            } label: {
                Label {
                    Text(RootTab.settings.title)
                } icon: {
                    if let accountIcon { Image(uiImage: accountIcon) } else { Image(systemName: RootTab.settings.systemImage) }
                }
            }
        }
        .background { if AgentsEntry.isShown { BotsTabMenuHost() } }
        .onChange(of: shell.sidebarToggleRequest) { shell.toggleChatAndList() }
        .task(id: app.account.state) {
            if app.account.state.isSignedIn, app.account.summary == nil { await app.account.refreshSummary() }
        }
        .task(id: icon) { await drawAccountIcon() }
    }

    private var icon: AccountTabIconLogic.Icon { AccountTabIconLogic.icon(app.account.state, app.account.summary) }

    private func drawAccountIcon() async {
        guard case .person(let initials, let picture) = icon else { return accountIcon = nil }
        accountIcon = AccountTabIcon.initials(initials)
        guard let picture, let image = await AccountTabIcon.picture(picture), !Task.isCancelled else { return }
        accountIcon = image
    }
}

/// The pages of the Chats tab: Archived chats over the list, and a chat over either.
enum ChatRoute: Hashable { case archived, chat }

private struct ChatsTab: View {
    @Environment(ShellModel.self) private var shell

    /// The chat is pushed while `isChatOpen`, so a launch lands in the chat and Back lands on the list.
    private var path: Binding<[ChatRoute]> {
        Binding(
            get: { (shell.isArchiveOpen ? [.archived] : []) + (shell.isChatOpen ? [.chat] : []) },
            set: {
                shell.isArchiveOpen = $0.contains(.archived)
                shell.isChatOpen = $0.contains(.chat)
            })
    }

    var body: some View {
        NavigationStack(path: path) {
            ChatListScreen()
                .navigationDestination(for: ChatRoute.self) { route in
                    switch route {
                    case .archived: ArchivedChatsScreen()
                    case .chat: ChatDestination().toolbar(.hidden, for: .tabBar)
                    }
                }
        }
    }
}

private struct Detail: View {
    @Environment(ShellModel.self) private var shell
    /// Nothing is pushed on a chat. It has a path so that its stack has the element type of the others.
    @State private var chatPath: [DetailRoute] = []

    var body: some View {
        switch shell.padArea {
        case .bots: AgentsSheet(isTab: true)
        case .tasks: TasksTab()
        case .apps: AppsSheet(isTab: true, listsArtifacts: false)
        case .artifacts: ArtifactsSheet(showsClose: false)
        case nil: NavigationStack(path: $chatPath) { ChatDestination() }
        }
    }
}

struct ChatDestination: View {
    var body: some View {
        // A bar under the navigation bar. An inset draws in the bar's space and covers Back, the title and New chat.
        ChatScreen()
            .safeAreaBar(edge: .top, spacing: 0) { DownloadProgressBanner() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chat.detail")
    }
}
