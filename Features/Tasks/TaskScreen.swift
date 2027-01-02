import SwiftUI

/// One task: how it goes, its steps, its messages with what it made, and a field that writes to it.
struct TaskScreen: View {
    let id: String
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell

    var body: some View {
        let task = app.agents.agentTask(id), thread = app.agents.chat(ofAgentTask: id)
        let isGone = task == nil || thread == nil
        ZStack {
            if let task, let thread {
                TaskPage(task: task, thread: thread)
            } else {
                ContentUnavailableView("Task Deleted", systemImage: RootTab.tasks.systemImage)
            }
        }
        // Something else deleted it while the page was open, such as the end of its bot.
        .onChange(of: isGone) { if isGone { shell.taskDeleted(id) } }
    }
}

private struct TaskPage: View {
    let task: AgentTaskRecord
    let thread: ThreadRecord

    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(ModelRegistry.self) private var registry
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell
    @Environment(\.modelContext) private var context
    /// Answers a call that has to ask first. The runner writes everything else.
    @State private var chat: ChatViewModel?
    @State private var screenID = UUID()
    @State private var text = ""
    @State private var isStarting = false
    @State private var isDeleting = false
    @State private var failure: String?

    var body: some View {
        let item = app.agents.item(of: task)
        let messages = thread.messages.sorted { $0.createdAt < $1.createdAt }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !item.steps.isEmpty { steps(item.steps) }
                ForEach(messages) { message in
                    MessageRow(
                        message: message, isStreamingThis: LiveReplies.shared.ids.contains(message.id), showsRegenerate: false,
                        onRegenerate: {}, showsDetails: settings.showResponseDetails, onFailureAction: fix)
                        .environment(\.richAnswer, canAnswer(message, last: messages.last, item) ? answer : nil)
                }
                if !item.made.isEmpty { results(item.made) }
                if item.state == .needsInput, let question = item.detail {
                    Label(question, systemImage: "questionmark.bubble")
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardSurface()
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("task.question")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical)
            .readableWidth()
        }
        .defaultScrollAnchor(.bottom)
        // The soft edge lets large text show through the status.
        .scrollEdgeEffectStyle(.hard, for: .top)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("task")
        .navigationTitle(task.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { actions(item) }
        .safeAreaBar(edge: .top, spacing: 0) { status(item) }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                PendingApprovalBar(reply: messages.last)
                // Without its bot nobody would answer.
                if app.agents.agent(task.agentID) != nil {
                    TaskField(
                        text: $text, prompt: AgentTaskLogic.prompt(item.state, botName: item.botName),
                        canSend: !isStarting && !AgentTaskLogic.canStop(item.state), send: { goOn(.typed(text)) }
                    ) { EmptyView() }
                }
            }
        }
        .onAppear { chat = OpenChatsStore.shared.open(thread.id, on: screenID) { makeChat() } }
        .onDisappear { OpenChatsStore.shared.close(screen: screenID) }
        // A run that stops to ask while its page is open shows its card at once.
        // Not on the state, which says so while the runner still writes the reply.
        .onChange(of: app.agents.isParked(task.id)) { chat?.resumeWaitingRun() }
        .onChange(of: models.models.map(\.id)) { chat?.resumeWaitingRun() }
        .confirmationDialog("Delete this task?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete Task", role: .destructive) { delete() }.accessibilityIdentifier("task.delete.confirm")
        } message: {
            Text("Its messages and what it made on this device are deleted too.")
        }
        .failureAlert($failure)
    }

    private func status(_ item: AgentTaskItem) -> some View {
        HStack(spacing: 12) {
            TaskRing(state: item.state, steps: item.steps)
            VStack(alignment: .leading, spacing: 2) {
                Text(AgentTaskLogic.title(item.state)).font(.headline)
                Text(AgentTaskLogic.progress(item.steps) ?? item.botName).font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("task.status")
            Spacer(minLength: 8)
            if AgentTaskLogic.canStop(item.state) {
                Button("Stop", role: .destructive) { perform { try app.agents.stopAgentTask(task.id) } }
                    .accessibilityIdentifier("task.stop")
            } else if AgentTaskLogic.canContinue(item.state) {
                Button("Continue") { goOn(.automatic(AgentTaskLogic.continuePrompt)) }
                    .disabled(isStarting)
                    .accessibilityIdentifier("task.continue")
            } else if item.state == .review {
                Button("Looks Good") { perform { try app.agents.acceptAgentTask(task.id) } }
                    .accessibilityIdentifier("task.accept")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .readableWidth()
        .padding(.vertical, 8)
    }

    private func steps(_ steps: [AgentTaskStep]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                Label(step.title, systemImage: step.isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(step.isDone ? .secondary : .primary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(step.title)
                    .accessibilityValue(step.isDone ? "Done" : "To do")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.steps")
    }

    private func results(_ made: [AgentTaskItem.Made]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Results").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(made, id: \.artifactID) { TaskMadeButton(made: $0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.results")
    }

    @ToolbarContentBuilder private func actions(_ item: AgentTaskItem) -> some ToolbarContent {
        if app.agents.agent(task.agentID) != nil {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Open Chat", systemImage: "bubble.left.and.bubble.right") {
                    shell.openChat(of: task.agentID, in: app, failure: $failure)
                }
                .accessibilityHint("Opens the chat with \(item.botName)")
                .accessibilityIdentifier("task.open-chat")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") {
                Button("Delete Task", systemImage: "trash", role: .destructive) { isDeleting = true }
                    .accessibilityIdentifier("task.delete")
            }
            .accessibilityIdentifier("task.more")
        }
    }

    // MARK: - Actions

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }

    private func delete() {
        let id = task.id
        shell.taskDeleted(id)
        perform { try app.agents.deleteAgentTask(id) }
    }

    /// The words stay in the field until the bot has them.
    private func goOn(_ question: AgentRunner.Question) {
        isStarting = true
        Task {
            if await start(question), case .typed(let sent) = question, text == sent { text = "" }
        }
    }

    /// False when the turn did not start.
    private func start(_ question: AgentRunner.Question) async -> Bool {
        isStarting = true
        defer { isStarting = false }
        do {
            guard let runner = app.agents.taskRunner else { throw AgentStoreError.cannotRunYet }
            try await runner.goOn(withTask: task.id, asking: question)
            return true
        } catch {
            failure = error.localizedDescription
            return false
        }
    }

    /// Only the last reply, while no turn is going on.
    private func canAnswer(_ message: MessageRecord, last: MessageRecord?, _ item: AgentTaskItem) -> Bool {
        message.id == last?.id && !isStarting && !AgentTaskLogic.canStop(item.state) && app.agents.agent(task.agentID) != nil
    }

    /// The words on a card are the bot's, so an address in them is not the user's.
    private func answer(_ text: String) async -> Bool { await start(.offered(text)) }

    /// The button on a failed reply.
    private func fix(_ action: ReplyFailure.Action) {
        switch action {
        case .retry, .shortenChat: goOn(.automatic(AgentTaskLogic.continuePrompt))
        // The model of a task is the one of its bot, and is changed there.
        case .chooseModel, .askCloudModel: shell.openAgents([.agent(task.agentID)])
        case .openSettings: shell.presentSettings(destination: .localModels)
        case .signIn:
            Task {
                do { try await app.account.signIn(mode: .signIn) } catch { failure = error.localizedDescription }
            }
        }
    }

    /// Asks with the cards of the app, so what the runner left waiting can be allowed here and nowhere else.
    private func makeChat() -> ChatViewModel {
        let chat = ChatViewModel(
            thread: thread, context: context, registry: registry, settings: settings, models: models,
            toolHost: { [app] in app.tools.makeHost(approver: $0.approver ?? app.toolApprovals, context: $0) },
            approver: app.toolApprovals, isOnline: { [app] in app.network.isOnline },
            skipsToolsOffline: { [app] in app.tools.skipsOffline($0) }, connectTools: { [app] in app.tools.connect($0) },
            agents: app.agents)
        chat.subagentsEnabled = { false }
        return chat
    }
}
