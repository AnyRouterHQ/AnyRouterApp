import SwiftUI

/// One bot: its face, what it does or needs, and what a person does most. The rest is one page away.
struct AgentScreen: View {
    let id: String
    let onEdit: (AgentInstanceRecord) -> Void

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var deletingID: String?
    @State private var failure: String?

    var body: some View {
        if let agent = app.agents.agent(id) {
            content(agent)
        } else {
            ContentUnavailableView("Bot Deleted", systemImage: AgentFormLogic.defaultSymbol)
        }
    }

    private func content(_ agent: AgentInstanceRecord) -> some View {
        let runs = app.agents.runs(for: id)
        return List {
            header(agent)
            ForEach(runs.filter { $0.status == .waitingApproval }) { waitingSection($0) }
            actions(agent, running: app.agents.runningInChat(of: id))
            more(agent, runs: runs)
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("agent.page")
        .navigationTitle(agent.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    AgentActions(
                        app: app, shell: shell, agent: agent, opensAndRuns: false, onEdit: onEdit, deletingID: $deletingID,
                        failure: $failure)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("agent.menu")
            }
        }
        .agentDeletion($deletingID) { id in
            do {
                try app.agents.delete(id)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
        .failureAlert($failure)
    }

    // MARK: - Sections

    private func header(_ agent: AgentInstanceRecord) -> some View {
        Section {
            VStack(spacing: 8) {
                AgentFace(agent: agent, size: 88).accessibilityHidden(true)
                Text(AgentListLogic.text(app.agents.status(of: agent), now: .now))
                    .font(.headline)
                    .accessibilityIdentifier("agent.status")
                if !agent.setup.goal.isEmpty {
                    Text(agent.setup.goal).foregroundStyle(.secondary).accessibilityIdentifier("agent.goal")
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.clear)
    }

    /// The answer itself is given in the chat or on the page of the task, where the bot says why it asks.
    private func waitingSection(_ run: AgentInstanceRun) -> some View {
        Section("Needs Your OK") {
            if let question = app.agents.question(of: run) { Text(question).accessibilityIdentifier("agent.question") }
            if case .task(let task) = app.agents.page(of: run) {
                Button("Open Task", systemImage: "hand.raised") { shell.openTask(task) }
                    .accessibilityIdentifier("agent.review-task")
            } else {
                Button("Answer in Chat", systemImage: "hand.raised") { openChat() }
                    .accessibilityIdentifier("agent.review")
            }
            Button("Stop Run", systemImage: "stop.circle", role: .destructive) { stop(run) }
                .accessibilityIdentifier("agent.waiting.stop")
        }
    }

    private func actions(_ agent: AgentInstanceRecord, running: AgentInstanceRun?) -> some View {
        let isPaused = agent.status == .paused
        return Section {
            Button("Open Chat", systemImage: "bubble.left.and.bubble.right") { openChat() }
                .accessibilityIdentifier("agent.open-chat")
            if let running {
                Button("Stop Run", systemImage: "stop.circle", role: .destructive) { stop(running) }
                    .accessibilityIdentifier("agent.stop")
            } else {
                Button("Run Now", systemImage: "play") { app.agents.runNow(id, failure: $failure) }
                    .disabled(!app.agents.canRunNow || isPaused)
                    .accessibilityIdentifier("agent.run-now")
            }
        } footer: {
            if isPaused {
                Text(AgentStoreError.paused.localizedDescription)
            } else if !app.agents.canRunNow {
                Text(AgentStoreError.cannotRunYet.localizedDescription)
            }
        }
    }

    private func more(_ agent: AgentInstanceRecord, runs: [AgentInstanceRun]) -> some View {
        let schedules = app.agents.schedules(for: id)
        return Section {
            row("When It Runs", "clock", .schedules(id), value: AgentScheduleTextLogic.count(schedules.count(where: \.isEnabled)))
                .accessibilityIdentifier("agent.schedules")
            row("Runs", "clock.arrow.circlepath", .runs(id), value: runs.count.formatted())
                .accessibilityIdentifier("agent.runs")
            row("Memory", "brain", .memory(id), value: app.agents.memory(for: id).count.formatted())
                .accessibilityIdentifier("agent.memory")
            row("Setup", "slider.horizontal.3", .setup(id), value: AgentFormLogic.modelName(agent.modelRef, in: app.models.models))
                .accessibilityIdentifier("agent.setup")
        }
    }

    private func row(_ title: String, _ symbol: String, _ route: AgentRoute, value: String) -> some View {
        NavigationLink(value: DetailRoute.bots(route)) {
            LabeledContent { Text(value) } label: { Label(title, systemImage: symbol) }
        }
    }

    // MARK: - Actions

    private func openChat() { shell.openChat(of: id, in: app, failure: $failure) }

    private func stop(_ run: AgentInstanceRun) {
        do { try app.agents.stopRun(run.id) } catch { failure = error.localizedDescription }
    }
}
