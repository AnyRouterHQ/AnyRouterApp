import SwiftData
import SwiftUI

/// The sidebar of a regular-width window: search, Everything and the areas, then every chat, and the account at the bottom.
/// The iPhone has `ChannelPanel` in its place.
struct ThreadSidebar: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()
    /// Read again when the app comes back, so a window left open overnight does not still say "Today".
    @State private var now = Date.now
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Arrow keys change the selection. A tap goes through the button of the row, also on the row that is selected.
    private var selection: Binding<SidebarItem?> {
        Binding(get: { shell.sidebarItem }, set: { if let item = $0 { shell.pick(item) } })
    }

    private var path: Binding<[ChatRoute]> {
        Binding(
            get: { shell.isArchiveOpen ? [.archived] : [] },
            set: { shell.isArchiveOpen = $0.contains(.archived) })
    }

    var body: some View {
        NavigationStack(path: path) {
            list
                .navigationTitle("AnyRouter")
                .searchable(
                    text: $query, isPresented: Bindable(shell).isSearchPresented,
                    placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { shell.newChat() } label: { Label("New chat", systemImage: "square.and.pencil") }
                            .accessibilityIdentifier("sidebar.compose")
                    }
                }
                .navigationDestination(for: ChatRoute.self) { _ in ArchivedChatsScreen() }
        }
        .onAppear { now = .now }
        .onChange(of: shell.isSearchPresented) { _, presented in if !presented { query = "" } }
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
    }

    private var list: some View {
        let results = isSearching ? ThreadSearchLogic.results(in: threads, query: query) : []
        return List(selection: selection) {
            if isSearching {
                ThreadSearchResults(results: results, now: now, summaries: summaries, editing: $editing)
            } else {
                areas
                chats
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("chats.list")
        .overlay {
            if isSearching, results.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .safeAreaBar(edge: .bottom) { SidebarAccountButton() }
        .threadEditingDialogs($editing)
    }

    private var areas: some View {
        Section {
            Button { shell.pick(.chat(shell.everythingID)) } label: {
                if typeSize.isAccessibilitySize {
                    Text("Everything")
                } else {
                    Label { Text("Everything") } icon: { EverythingFace(size: 24) }
                }
            }
            .foregroundStyle(.primary)
            .tag(SidebarItem.chat(shell.everythingID))
            .accessibilityIdentifier("menu.everything")
            if AgentsEntry.isShown { AgentsEntry().tag(SidebarItem.area(.bots)) }
            if AgentsEntry.isShown { TasksEntry().tag(SidebarItem.area(.tasks)) }
            area(.running, "Running", symbol: ShellSymbol.running, id: "sidebar-running")
            area(.apps, "Apps", symbol: ShellSymbol.apps, id: "sidebar-apps")
            area(.artifacts, "Artifacts", symbol: ShellSymbol.artifacts, id: "sidebar-artifacts")
        }
    }

    @ViewBuilder private var chats: some View {
        let sections = ThreadListLogic.sections(from: threads, includesBots: !AgentsEntry.isShown, except: shell.everythingID)
        let archivedCount = ThreadListLogic.archived(from: threads).count
        if archivedCount > 0 {
            Button { shell.isArchiveOpen = true } label: { areaLabel("Archived chats", symbol: ShellSymbol.archived) }
                .foregroundStyle(.primary)
                .badge(archivedCount)
                .accessibilityIdentifier("chats.archived")
        }
        ThreadSections(sections: sections, now: now, summaries: summaries, editing: $editing) { shell.pick(.chat($0)) }
        if sections.isEmpty {
            Text("No chats yet").foregroundStyle(.secondary)
        }
    }

    private func area(_ area: PadArea, _ title: LocalizedStringKey, symbol: String, id: String) -> some View {
        Button { shell.pick(.area(area)) } label: { areaLabel(title, symbol: symbol) }
            .foregroundStyle(.primary)
            .tag(SidebarItem.area(area))
            .accessibilityIdentifier(id)
    }

    /// Words only at accessibility sizes: next to its symbol "Artifacts" broke in the middle.
    @ViewBuilder private func areaLabel(_ title: LocalizedStringKey, symbol: String) -> some View {
        if typeSize.isAccessibilitySize { Text(title) } else { Label(title, systemImage: symbol) }
    }
}

/// Opens Settings. Signed in, it shows whose account it is and the credit that is left.
private struct SidebarAccountButton: View {
    @Environment(ShellModel.self) private var shell
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    private var summary: AccountSummary? { app.account.state.isSignedIn ? app.account.summary : nil }

    var body: some View {
        Button { shell.presentSettings() } label: {
            HStack {
                if let summary, !typeSize.isAccessibilitySize {
                    AccountHeader(summary: summary, subtitle: summary.usageLine)
                    Spacer()
                    Image(systemName: "gearshape")
                } else {
                    Label("Settings", systemImage: "gearshape")
                    Spacer()
                }
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle)
        .padding(.horizontal)
        .padding(.bottom, 8)
        // Like the system's bars, which stop growing: at the largest size the button covered the last two chats.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityLabel("Settings")
        .accessibilityValue([summary?.title, summary?.usageLine].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("sidebar.settings")
        .task(id: app.account.state) { await app.account.refreshSummary() }
    }
}

#Preview("Sidebar") {
    let container = try! ModelContainer.anyRouter(inMemory: true)
    for (i, title) in ["Trip to Lisbon", "Swift concurrency", "Recipe ideas"].enumerated() {
        container.mainContext.insert(ThreadRecord(title: title, isPinned: i == 0))
    }
    return ThreadSidebar()
        .environment(ShellModel())
        .environment(AppState())
        .modelContainer(container)
}
