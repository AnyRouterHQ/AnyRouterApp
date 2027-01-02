import SwiftData
import SwiftUI

/// The channels of the compact root, beside the screen that moved aside: search, Everything, the bots, then every chat, with
/// Bots, Apps, Archived and the account at the foot. A regular-width window has `ThreadSidebar` in its place.
struct ChannelPanel: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var footIconWidth: CGFloat = 32
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()
    /// Read again when the app comes back, so a panel left open overnight does not still say "Today".
    @State private var now = Date.now
    @State private var query = ""
    @State private var file: ChannelSearchResults.OpenFile?
    @State private var failure: String?

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var path: Binding<[ChatRoute]> {
        Binding(
            get: { shell.isArchiveOpen ? [.archived] : [] },
            set: { shell.isArchiveOpen = $0.contains(.archived) })
    }

    var body: some View {
        NavigationStack(path: path) {
            list
                .navigationTitle("AnyRouter")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $query, isPresented: Bindable(shell).isSearchPresented,
                    placement: .navigationBarDrawer(displayMode: .always), prompt: "Chats, tasks, files, bots")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { shell.newChat() } label: { Label("New chat", systemImage: "square.and.pencil") }
                            .accessibilityIdentifier("sidebar.compose")
                    }
                }
                .navigationDestination(for: ChatRoute.self) { _ in ArchivedChatsScreen() }
        }
        .onChange(of: shell.isSearchPresented) { _, presented in if !presented { query = "" } }
        .onChange(of: scenePhase) { if scenePhase == .active { now = .now } }
        .sheet(item: $file) { ArtifactViewerSheet(item: $0.item, record: $0.record).presentationSizing(.page) }
        .failureAlert($failure)
        .accessibilityAction(.escape) { shell.isPanelOpen = false }
    }

    private var list: some View {
        List {
            if isSearching {
                ChannelSearchResults(
                    query: query, threads: threads, now: now, summaries: summaries, editing: $editing, file: $file, failure: $failure)
            } else {
                // A search starts from every chat: over the keyboard, the channels and the foot left none of them in sight.
                if !shell.isSearchPresented {
                    channels
                    // The foot would cover half the screen at these sizes. Over the chats, because nobody finds it under them.
                    if typeSize.isAccessibilitySize { Section { foot } }
                }
                ThreadSections(
                    sections: ThreadListLogic.sections(
                        from: threads, includesBots: !AgentsEntry.isShown, except: shell.everythingID),
                    now: now, summaries: summaries, editing: $editing
                ) { shell.openFromSearch(threadID: $0) }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("chats.list")
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize, !shell.isSearchPresented {
                VStack(alignment: .leading, spacing: 0) {
                    Divider().padding(.bottom, 8)
                    foot
                }
                .buttonStyle(.plain)
                .labelReservedIconWidth(footIconWidth)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                // Four rows of plain text: the chats that pass under a bar without a fill showed through them.
                .background(Color(.systemBackground))
            }
        }
        .threadEditingDialogs($editing)
    }

    @ViewBuilder private var channels: some View {
        let waiting = app.agents.waitingCountWithChannels
        Section {
            Button { shell.openEverything() } label: {
                ChannelRow(name: "Everything", line: ChannelPanelLogic.everythingLine(waiting: waiting), needsYou: waiting > 0) {
                    EverythingFace(size: 40)
                }
            }
            .listRowBackground(highlight(shell.isEverythingOpen))
            .accessibilityAddTraits(shell.isEverythingOpen ? .isSelected : [])
            .accessibilityIdentifier("menu.everything")
            if AgentsEntry.isShown {
                let agents = Dictionary(app.agents.agents.map { ($0.id, $0) }) { first, _ in first }
                ForEach(AgentListLogic.sorted(app.agents.agents.map { app.agents.row(for: $0, now: now) })) { row in
                    if let agent = agents[row.id] { bot(row, agent) }
                }
                if ChannelsEntry.isShown {
                    ForEach(app.agents.channels) { channel in
                        let row = app.agents.row(for: channel)
                        Button { shell.openAgents([.channel(channel.id)]) } label: {
                            ChannelRow(name: row.name, line: row.line, needsYou: row.status.asksForAttention) {
                                ChannelFaces(ids: channel.memberIDs, size: 40)
                            }
                        }
                        .accessibilityIdentifier("menu.channel.\(channel.id)")
                    }
                }
                Button { shell.requestNewBot() } label: {
                    HStack(spacing: 12) {
                        if !typeSize.isAccessibilitySize {
                            Image(systemName: "plus").frame(minWidth: 40, minHeight: 40).background(ARPalette.bubble, in: .circle)
                                .accessibilityHidden(true)
                        }
                        Text("New Bot").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .accessibilityIdentifier("menu.new-bot")
            }
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
    }

    private func bot(_ row: AgentListLogic.Row, _ agent: AgentInstanceRecord) -> some View {
        let isOpen = openBotID == row.id
        return Button { shell.openChat(of: row.id, in: app, failure: $failure) } label: {
            ChannelRow(name: row.name, line: row.line, needsYou: row.status.asksForAttention) {
                AgentFace(agent: agent, size: 40, isStill: true).accessibilityHidden(true)
            }
        }
        .listRowBackground(highlight(isOpen))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .contextMenu { page(of: row) }
        .accessibilityActions { page(of: row) }
        .accessibilityIdentifier("panel.bot.\(row.id)")
    }

    private func page(of row: AgentListLogic.Row) -> some View {
        Button("Bot Page", systemImage: "info.circle") { shell.openBotPage(row.id) }
    }

    private var openBotID: String? { threads.first { $0.id == shell.selectedThreadID }?.agentID }

    @ViewBuilder private func highlight(_ isOpen: Bool) -> some View {
        if isOpen { Color.clear.cardSurface().padding(.horizontal, 8) } else { Color.clear }
    }

    // MARK: - Foot

    @ViewBuilder private var foot: some View {
        HStack {
            if AgentsEntry.isShown {
                row("Bots", ShellSymbol.bots, id: "menu.bots") { shell.openAgents([]) }
                    .accessibilityValue(
                        app.agents.waitingCountWithChannels == 0 ? "" : "\(app.agents.waitingCountWithChannels) waiting for you")
                    .contextMenu { quickList }
                    .accessibilityActions { quickList }
            }
            row("Apps", ShellSymbol.apps, id: "menu.apps") { shell.open(.apps) }
        }
        // In a list, two buttons of one row need a style of their own.
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        row("Archived", ShellSymbol.archived, id: "chats.archived") { shell.isArchiveOpen = true }
        Button { shell.presentSettings() } label: {
            Label {
                VStack(alignment: .leading) {
                    Text("Account and settings")
                    if let line = accountLine { Text(line).font(.caption).foregroundStyle(ARPalette.quiet) }
                }
            } icon: {
                AccountIcon()
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .accessibilityLabel("Settings")
        .accessibilityValue(accountLine ?? "")
        .accessibilityIdentifier("menu.settings")
    }

    private var accountLine: String? { app.account.state.isSignedIn ? app.account.summary?.usageLine : nil }

    private func row(_ title: LocalizedStringKey, _ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .accessibilityIdentifier(id)
    }

    /// Press and hold Bots for the quick list of bots, then slide to one and let go. A tap still opens Bots.
    private var quickList: some View {
        BotQuickListButtons(
            entries: app.agents.quickList,
            open: { shell.openChat(of: $0, in: app, failure: $failure) },
            create: { shell.requestNewBot() })
    }
}
