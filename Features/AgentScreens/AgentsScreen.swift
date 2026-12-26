import SwiftUI

enum AgentRoute: Hashable {
    /// Only in the Bots tab. A regular-width window shows the chat beside the sidebar.
    case chat(String)
    case agent(String)
    case schedules(String)
    case memory(String)
    case runs(String)
    case run(agentID: String, runID: String)
    case setup(String)
    case channel(String)
    case channelPage(String)
    case channelMember(channelID: String, botID: String)
    case channelLimits(String)
    /// All the work behind one answer, by the id of its request.
    case channelRequest(String)
    /// The work of one bot, by the id of its task.
    case channelWork(String)

    /// The bot whose page or chat this is, nil for the pages of a channel.
    var agentID: String? {
        switch self {
        case .chat(let id), .agent(let id), .schedules(let id), .memory(let id), .runs(let id), .run(let id, _), .setup(let id): id
        case .channel, .channelPage, .channelMember, .channelLimits, .channelRequest, .channelWork: nil
        }
    }

    var isChat: Bool { if case .chat = self { true } else { false } }
}

/// The Bots tab on iPhone. On iPad, Bots beside the sidebar, or the sheet with a bot's page over its chat. The forms are presented from here and not
/// from a page, so a page that goes away, such as for a tapped notification, does not take unsaved changes with it.
struct AgentsSheet: View {
    var isTab = false

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var isCreating = false
    /// The bot that was just made. Its chat opens once the form is gone.
    @State private var createdID: String?
    @State private var editing: AgentInstanceRecord?
    @State private var isCreatingChannel = false
    /// The channel that was just made, as `createdID`.
    @State private var createdChannelID: String?
    @State private var editingChannel: ChannelRecord?
    @State private var failure: String?
    /// The pages on the stack: `shell.agentPath`, once Bots is on screen. On iOS 27 a page pushed in the turn that
    /// switches to this tab comes out blank (a bot's chat opened from search, screen run 51843188183).
    @State private var pages: [DetailRoute] = []
    @State private var isOnScreen = false

    private var path: Binding<[DetailRoute]> {
        Binding(get: { pages }, set: {
            pages = $0
            shell.agentPath = $0.compactMap(\.agentRoute)
        })
    }

    private func showPages() {
        let next = shell.agentPath.map(DetailRoute.bots)
        if isOnScreen || pages.starts(with: next) { pages = next }
    }

    var body: some View {
        NavigationStack(path: path) {
            AgentsScreen(
                onCreate: { isCreating = true }, onEdit: { editing = $0 }, onCreateChannel: { isCreatingChannel = true },
                onEditChannel: { editingChannel = $0 })
                .toolbar {
                    if !isTab {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                    }
                }
                .navigationDestination(for: DetailRoute.self) { destination in
                    if let route = destination.agentRoute { page(route) }
                }
        }
        .sheet(isPresented: $isCreating, onDismiss: openCreated) {
            NewBotSheet(draft: app.agents.newBotDraft()) { createdID = $0 }.presentationSizing(.form)
        }
        .sheet(item: $editing) { AgentFormSheet(agent: $0).presentationSizing(.form) }
        .sheet(isPresented: $isCreatingChannel, onDismiss: openCreatedChannel) {
            NewChannelSheet { createdChannelID = $0 }.presentationSizing(.form)
        }
        .sheet(item: $editingChannel) { ChannelFormSheet(channel: $0).presentationSizing(.form) }
        .failureAlert($failure)
        .task {
            isOnScreen = true
            showPages()
        }
        .onDisappear { isOnScreen = false }
        .onChange(of: shell.agentPath) { showPages() }
        .onChange(of: shell.wantsNewBot, initial: true) {
            if shell.takeNewBotRequest() { isCreating = true }
        }
    }

    @ViewBuilder private func page(_ route: AgentRoute) -> some View {
        switch route {
        case .chat: ChatDestination().toolbar(.hidden, for: .tabBar)
        case .agent(let id): AgentScreen(id: id) { editing = $0 }
        case .schedules(let id): AgentSchedulesScreen(agentID: id)
        case .memory(let id): AgentMemoryScreen(agentID: id)
        case .runs(let id): AgentRunsScreen(agentID: id)
        case .run(let agentID, let runID): AgentRunScreen(agentID: agentID, runID: runID)
        case .setup(let id): AgentSetupScreen(id: id) { editing = $0 }
        case .channel(let id): ChannelScreen(id: id).id(id).toolbar(.hidden, for: .tabBar)
        case .channelPage(let id): ChannelPage(id: id) { editingChannel = $0 }
        case .channelMember(let channelID, let botID): ChannelMemberScreen(channelID: channelID, botID: botID)
        case .channelLimits(let id): ChannelLimitsScreen(id: id)
        case .channelRequest(let id): ChannelRequestScreen(id: id)
        case .channelWork(let taskID): ChannelWorkScreen(taskID: taskID)
        }
    }

    /// The schedules turn on here and not in the form, because that is when iOS asks about notifications.
    private func openCreated() {
        guard let id = createdID else { return }
        createdID = nil
        shell.openChat(of: id, in: app, failure: $failure)
        do { try app.agents.turnOnSchedules(of: id) } catch { failure = error.localizedDescription }
    }

    private func openCreatedChannel() {
        guard let id = createdChannelID else { return }
        createdChannelID = nil
        shell.agentPath = [.channel(id)]
    }
}

/// The user's bots and channels in one list. A tap on a row opens the chat, a tap on the face the page.
struct AgentsScreen: View {
    let onCreate: () -> Void
    let onEdit: (AgentInstanceRecord) -> Void
    let onCreateChannel: () -> Void
    let onEditChannel: (ChannelRecord) -> Void

    /// More moving faces than this make a list restless.
    private static let movingFaces = 3

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var deletingID: String?
    @State private var deletingChannelID: String?
    /// The note stays, with its progress, while its fix runs.
    @State private var fixing: AgentListLogic.SyncNote?
    @State private var failure: String?

    var body: some View {
        let store = app.agents, now = Date.now
        let agents = Dictionary(store.agents.map { ($0.id, $0) }) { first, _ in first }
        let listed = ChannelsEntry.isShown ? store.channels : []
        let channels = Dictionary(listed.map { ($0.id, $0) }) { first, _ in first }
        let rows = AgentListLogic.sorted(store.agents.map { store.row(for: $0, now: now) } + listed.map { store.row(for: $0) })
        let moving = rows.filter { $0.status == .running || store.isReplying($0.id) }.prefix(Self.movingFaces).map(\.id)
        let note = fixing ?? syncNote
        List {
            if let note {
                FixRow(
                    text: note.text, fix: note.fix.map { $0 == .signIn ? "Sign in again" : "Try again" }, isWorking: fixing != nil,
                    action: { fix(note) })
                    .accessibilityIdentifier("agents.sync-error")
                // As an overlay it would lie over the note and could take its tap.
                if rows.isEmpty { empty.listRowSeparator(.hidden) }
            }
            ForEach(rows) { row in
                if let agent = agents[row.id] {
                    self.row(row, agent, isStill: !moving.contains(row.id), now: now)
                } else if let channel = channels[row.id] {
                    self.row(row, channel, now: now)
                }
            }
        }
        .listStyle(.plain)
        .readableList()
        .accessibilityIdentifier("agents.list")
        .overlay {
            if rows.isEmpty, note == nil { empty }
        }
        .navigationTitle("Bots")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if ChannelsEntry.isShown {
                    Menu {
                        Button("New Bot", systemImage: RootTab.bots.systemImage, action: onCreate)
                            .accessibilityIdentifier("agents.new.bot")
                        Button("New Channel", systemImage: ChannelFormLogic.symbol, action: onCreateChannel)
                            .accessibilityIdentifier("agents.new.channel")
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                    .accessibilityIdentifier("agents.new")
                } else {
                    Button("New Bot", systemImage: "plus", action: onCreate).accessibilityIdentifier("agents.new")
                }
            }
        }
        .refreshable { await store.sync() }
        .agentDeletion($deletingID) { id in
            do { try store.delete(id) } catch { failure = error.localizedDescription }
        }
        .channelDeletion($deletingChannelID, failure: $failure)
        .failureAlert($failure)
    }

    private var syncNote: AgentListLogic.SyncNote? {
        AgentListLogic.syncNote(app.agents.syncState, isOnline: app.network.isOnline, mayRetry: app.agents.mayAsk(at: .now))
    }

    private func fix(_ note: AgentListLogic.SyncNote) {
        fixing = note
        Task {
            do { try await app.agents.repairSync { try await app.account.signInAgain() } } catch { failure = error.localizedDescription }
            fixing = nil
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No bots yet", systemImage: RootTab.bots.systemImage)
        } description: {
            Text("A bot does one thing for you, such as finding the news you care about every morning.")
        } actions: {
            Button("New Bot", action: onCreate)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("agents.empty.new")
        }
    }

    /// Two buttons, so not a `NavigationLink`: the face leads to the page and the rest to the chat.
    private func row(_ row: AgentListLogic.Row, _ agent: AgentInstanceRecord, isStill: Bool, now: Date) -> some View {
        HStack(spacing: 12) {
            Button { shell.agentPath.append(.agent(row.id)) } label: {
                AgentFace(agent: agent, size: 52, isStill: isStill).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Page of \(row.name)")
            .accessibilityIdentifier("agents.face.\(row.id)")
            Button { shell.openChat(of: row.id, in: app, failure: $failure) } label: { text(row, now: now) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the chat")
                .accessibilityActions { actions(agent) }
                .accessibilityIdentifier("agents.row.\(row.id)")
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 64 }
        .contextMenu { actions(agent) }
    }

    private func row(_ row: AgentListLogic.Row, _ channel: ChannelRecord, now: Date) -> some View {
        HStack(spacing: 12) {
            Button { shell.agentPath.append(.channelPage(row.id)) } label: {
                ChannelFaces(ids: channel.memberIDs, size: 52).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Page of \(row.name)")
            .accessibilityIdentifier("channels.face.\(row.id)")
            Button { shell.agentPath.append(.channel(row.id)) } label: { text(row, now: now) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the channel")
                .accessibilityActions { actions(channel) }
                .accessibilityIdentifier("channels.row.\(row.id)")
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 64 }
        .contextMenu { actions(channel) }
    }

    private func text(_ row: AgentListLogic.Row, now: Date) -> some View {
        let needsYou = row.status.asksForAttention
        let date = row.date.map { Text(ThreadListLogic.dateLabel($0, now: now)).font(.subheadline).foregroundStyle(.secondary) }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.name).font(.headline).lineLimit(typeSize > .large ? nil : 1)
                Spacer(minLength: 8)
                if !typeSize.isAccessibilitySize { date }
            }
            Text(row.line)
                .font(needsYou ? .subheadline.weight(.semibold) : .subheadline)
                .foregroundStyle(needsYou ? .primary : .secondary)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
            if typeSize.isAccessibilitySize { date }
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(.rect)
    }

    private func actions(_ agent: AgentInstanceRecord) -> AgentActions {
        AgentActions(app: app, shell: shell, agent: agent, onEdit: onEdit, deletingID: $deletingID, failure: $failure)
    }

    private func actions(_ channel: ChannelRecord) -> ChannelActions {
        ChannelActions(
            app: app, shell: shell, channel: channel, onEdit: onEditChannel, deletingID: $deletingChannelID, failure: $failure)
    }
}
