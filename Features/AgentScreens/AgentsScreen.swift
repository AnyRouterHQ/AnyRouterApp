import SwiftUI

enum AgentRoute: Hashable {
    /// Only in the Bots tab. A regular-width window shows the chat beside the sidebar.
    case chat(String)
    case agent(String)
    case memory(String)
    case runs(String)
    case run(agentID: String, runID: String)

    var agentID: String {
        switch self {
        case .chat(let id), .agent(let id), .memory(let id), .runs(let id), .run(let id, _): id
        }
    }

    var isChat: Bool { if case .chat = self { true } else { false } }
}

/// The Bots tab on iPhone, and the sheet that the sidebar row opens on iPad.
struct AgentsSheet: View {
    var isTab = false

    @Environment(ShellModel.self) private var shell
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: Bindable(shell).agentPath) {
            AgentsScreen { shell.agentPath = [.agent($0)] }
                .toolbar {
                    if !isTab {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                    }
                }
                .navigationDestination(for: AgentRoute.self) { route in
                    switch route {
                    case .chat: ChatDestination().toolbar(.hidden, for: .tabBar)
                    case .agent(let id): AgentScreen(id: id)
                    case .memory(let id): AgentMemoryScreen(agentID: id)
                    case .runs(let id): AgentRunsScreen(agentID: id)
                    case .run(let agentID, let runID): AgentRunScreen(agentID: agentID, runID: runID)
                    }
                }
        }
    }
}

struct AgentsScreen: View {
    /// Called with the id of an agent the user just made.
    let onCreate: (String) -> Void

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @State private var creating = false
    @State private var editing: AgentInstanceRecord?
    @State private var deletingID: String?
    @State private var failure: String?

    private var rows: [AgentListLogic.Row] {
        let store = app.agents
        return store.agents.map { agent in
            let isPaused = agent.status == .paused
            return AgentListLogic.Row(
                id: agent.id, name: agent.name, icon: agent.icon, isPaused: isPaused,
                status: AgentListLogic.status(
                    isPaused: isPaused, isWaiting: store.waitingAgentIDs.contains(agent.id),
                    lastRun: store.runs(for: agent.id).first, nextDue: store.nextDue(for: agent.id)))
        }
    }

    var body: some View {
        let rows = rows
        List {
            if let note = AgentListLogic.syncNote(app.agents.syncState) {
                Section { ErrorLabel(note).accessibilityIdentifier("agents.sync-error") }
            }
            ForEach(AgentListLogic.sections(rows)) { section in
                Section(section.group.title) {
                    ForEach(section.rows) { row($0) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("agents.list")
        .overlay {
            if rows.isEmpty { empty }
        }
        .navigationTitle("Bots")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Bot", systemImage: "plus") { creating = true }
                    .accessibilityIdentifier("agents.new")
            }
        }
        .refreshable { await app.agents.sync() }
        .sheet(isPresented: $creating) {
            AgentFormSheet(new: app.agents.newBotDraft(), onSave: onCreate).presentationSizing(.form)
        }
        .sheet(item: $editing) { AgentFormSheet(agent: $0).presentationSizing(.form) }
        .agentDeletion($deletingID) { id in attempt { try app.agents.delete(id) } }
        .failureAlert($failure)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No bots yet", systemImage: AgentFormLogic.defaultSymbol)
        } description: {
            Text("Bots work toward a goal, remember what they learn, and can run on a schedule.")
        } actions: {
            Button("New Bot") { creating = true }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("agents.empty.new")
        }
    }

    private func row(_ row: AgentListLogic.Row) -> some View {
        NavigationLink(value: AgentRoute.agent(row.id)) {
            ListRow(row.name, secondary: statusText(row.status)) { AgentIcon(row.icon, id: row.id, size: 36) }
        }
        .accessibilityIdentifier("agents.row.\(row.id)")
        .swipeActions(allowsFullSwipe: false) {
            // Without the destructive role: that takes the row away at once, before the person confirms.
            Button("Delete", systemImage: "trash") { deletingID = row.id }.tint(.red)
            pauseButton(row).tint(.indigo)
        }
        .contextMenu {
            Button("Open Chat", systemImage: "bubble.left.and.bubble.right") {
                attempt { try shell.select(threadID: app.agents.openThread(for: row.id), closeSidebar: true) }
            }
            Button("Run Now", systemImage: "play") { run(row.id) }
                .disabled(!app.agents.canRunNow || row.isPaused)
            Button("Edit", systemImage: "pencil") { editing = app.agents.agent(row.id) }
            pauseButton(row)
            Button("Delete", systemImage: "trash", role: .destructive) { deletingID = row.id }
        }
    }

    private func statusText(_ status: AgentListLogic.Status) -> Text {
        let text = AgentListLogic.text(status, now: .now)
        guard let symbol = AgentListLogic.symbol(status) else { return Text(text) }
        return Text("\(Image(systemName: symbol)) \(text)")
    }

    private func pauseButton(_ row: AgentListLogic.Row) -> some View {
        Button(row.isPaused ? "Resume" : "Pause", systemImage: row.isPaused ? "play.circle" : "pause.circle") {
            attempt { try row.isPaused ? app.agents.resume(row.id) : app.agents.pause(row.id) }
        }
    }

    private func run(_ id: String) {
        Task {
            do { try await app.agents.runNow(id) } catch { failure = error.localizedDescription }
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}
