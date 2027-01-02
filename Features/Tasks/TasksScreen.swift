import SwiftData
import SwiftUI

/// The way into Tasks in the iPad sidebar, under Bots. On iPhone Tasks is a tab. Both show with Bots.
struct TasksEntry: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let waiting = app.agents.tasksThatNeedTheUser
        Button { shell.pick(.area(.tasks)) } label: {
            if typeSize.isAccessibilitySize { Text("Tasks") } else { Label("Tasks", systemImage: RootTab.tasks.systemImage) }
        }
        .foregroundStyle(.primary)
        .badge(waiting)
        .accessibilityValue(waiting == 0 ? "" : "\(waiting) waiting for you")
        .accessibilityIdentifier("sidebar-tasks")
    }
}

/// The Tasks tab on iPhone. On iPad the Tasks area is in the detail column.
struct TasksTab: View {
    @Environment(ShellModel.self) private var shell

    private var path: Binding<[DetailRoute]> {
        Binding(get: { shell.taskPath.map(DetailRoute.task) }, set: { shell.taskPath = $0.compactMap(\.taskID) })
    }

    var body: some View {
        NavigationStack(path: path) {
            TasksScreen()
                .navigationDestination(for: DetailRoute.self) { destination in
                    if let id = destination.taskID { TaskScreen(id: id).id(id).toolbar(.hidden, for: .tabBar) }
                }
        }
    }
}

/// What the bots do, and a field to give them more.
struct TasksScreen: View {
    /// Like other proactive agent apps: Today's work, or all of it.
    private enum Scope: String, CaseIterable { case today = "Today", all = "All" }

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    /// Nil shows every bot.
    @State private var filter: String?
    @State private var scope: Scope = .today
    @State private var query = ""
    @State private var failure: String?

    var body: some View {
        let store = app.agents
        let bots = store.agents
        // A bot that is deleted meanwhile filters nothing.
        let shownBot = filter.flatMap { id in bots.contains { $0.id == id } ? id : nil }
        let needle = ThreadSearchLogic.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let items = store.taskItems
        let shown = items.filter { item in
            guard scope == .all || AgentTaskLogic.isForToday(item, now: .now) else { return false }
            guard !needle.isEmpty else { return true }
            return ThreadSearchLogic.fold("\(item.title) \(item.detail ?? "") \(item.botName)").contains(needle)
        }
        let sections = AgentTaskLogic.sections(shown, of: shownBot)
        TimelineView(.everyMinute) { timeline in
            List {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.items) { row($0, now: timeline.date, showsBot: bots.count > 1 && shownBot == nil) }
                    } header: {
                        header(section)
                    }
                }
            }
            .listStyle(.plain)
            .readableList()
            .accessibilityIdentifier("tasks.list")
        }
        .overlay { if sections.isEmpty { empty(hasBots: !bots.isEmpty, hasTasks: !items.isEmpty) } }
        .navigationTitle("Tasks")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search tasks")
        .toolbar {
            if bots.count > 1 {
                ToolbarItem(placement: .primaryAction) { filterMenu(bots, shownBot) }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .top, spacing: 8) {
            Picker("When", selection: $scope) {
                ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .accessibilityIdentifier("tasks.scope")
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if !bots.isEmpty { TaskAddBar(bots: bots, failure: $failure) }
        }
        .failureAlert($failure)
    }

    private func header(_ section: AgentTaskLogic.Section) -> some View {
        HStack {
            Text(section.group.title)
            if section.group.needsAttention { Text(section.items.count, format: .number).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("tasks.section.\(section.id)")
    }

    private func row(_ item: AgentTaskItem, now: Date, showsBot: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open(item) } label: { TaskRow(item: item, now: now, showsBot: showsBot) }
                .buttonStyle(.plain)
                .accessibilityHint(item.target == .task(item.id) ? "Opens the task" : "Opens the chat")
                .accessibilityIdentifier("tasks.row.\(item.id)")
            if let newest = item.made.first {
                VStack(alignment: .leading, spacing: 0) {
                    TaskMadeButton(made: newest)
                    if let more = AgentTaskLogic.more(item.made) {
                        Button(more) { open(item) }
                            .font(.footnote)
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                            .accessibilityHint("Opens the task")
                            .accessibilityIdentifier("tasks.more.\(item.id)")
                    }
                }
                .padding(.leading, 48)
            }
        }
    }

    private func open(_ item: AgentTaskItem) {
        switch item.target {
        case .task(let id): shell.taskPath = [id]
        case .chat(let agentID): shell.openChat(of: agentID, in: app, failure: $failure)
        }
    }

    private func filterMenu(_ bots: [AgentInstanceRecord], _ shown: String?) -> some View {
        Menu {
            Picker("Bot", selection: $filter) {
                Text("All Bots").tag(String?.none)
                ForEach(bots) { Text($0.name).tag(Optional($0.id)) }
            }
        } label: {
            Label("Filter by Bot", systemImage: shown == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityValue(bots.first { $0.id == shown }?.name ?? "All Bots")
        .accessibilityIdentifier("tasks.filter")
    }

    @ViewBuilder private func empty(hasBots: Bool, hasTasks: Bool) -> some View {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ContentUnavailableView {
                Label(!hasTasks ? "No tasks yet" : scope == .today ? "Nothing today" : "No tasks of this bot", systemImage: RootTab.tasks.systemImage)
            } description: {
                if !hasTasks {
                    Text(hasBots ? "Add a task below, or ask a bot in its chat." : "A bot does the tasks. Make one first.")
                }
            } actions: {
                if !hasBots {
                    Button("Open Bots") { shell.openAgents([]) }.buttonStyle(.bordered).accessibilityIdentifier("tasks.open-bots")
                } else if hasTasks, scope == .today {
                    Button("Show All") { scope = .all }.buttonStyle(.bordered).accessibilityIdentifier("tasks.show-all")
                }
            }
        }
    }
}

/// The field that gives a bot a task, in Tasks and in Running. Its own view, so a typed letter does not read the list again.
struct TaskAddBar: View {
    let bots: [AgentInstanceRecord]
    var prompt = "Add a task"
    @Binding var failure: String?

    @Environment(AppState.self) private var app
    @State private var text = ""
    /// The bot that does the next task. Nil until the user picks one.
    @State private var chosenBot: String?
    @State private var isStarting = false

    var body: some View {
        if let bot = AgentTaskLogic.bot(for: chosenBot, among: bots) {
            let (id, name) = (bot.id, bot.name)
            TaskField(text: $text, prompt: prompt, canSend: !isStarting, send: { add(for: id) }) {
                Menu {
                    Picker("Bot", selection: Binding(get: { id }, set: { chosenBot = $0 })) {
                        ForEach(bots) { Text($0.name).tag($0.id) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(name)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                }
                .accessibilityLabel("Bot for this task")
                .accessibilityValue(name)
                .accessibilityIdentifier("tasks.bot")
            }
        }
    }

    /// The words stay in the field until the task is made.
    private func add(for agentID: String) {
        guard let runner = app.agents.taskRunner else { return failure = AgentStoreError.cannotRunYet.localizedDescription }
        let sent = text
        isStarting = true
        Task {
            do {
                try await runner.startTask(AgentTaskOrder(agentID: agentID, text: sent))
                if text == sent { text = "" }
            } catch {
                failure = error.localizedDescription
            }
            isStarting = false
        }
    }
}

/// Something a task made. A tap opens it.
struct TaskMadeButton: View {
    let made: AgentTaskItem.Made
    @Query private var records: [ArtifactRecord]
    @State private var isOpen = false

    init(made: AgentTaskItem.Made) {
        self.made = made
        let id = made.artifactID
        _records = Query(filter: #Predicate<ArtifactRecord> { $0.localID == id })
    }

    var body: some View {
        Button { isOpen = true } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(made.title).font(.subheadline)
                    Text(made.kind).font(.footnote).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: made.symbol)
            }
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("tasks.made.\(made.artifactID)")
        .sheet(isPresented: $isOpen) {
            if let record = records.first {
                ArtifactViewerSheet(item: ArtifactListLogic.item(record), record: record).presentationSizing(.page)
            }
        }
    }
}
