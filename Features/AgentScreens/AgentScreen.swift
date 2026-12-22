import SwiftUI

/// One agent: what it does now, its schedules, memory and runs.
struct AgentScreen: View {
    let id: String

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var editing: AgentInstanceRecord?
    @State private var schedule: AgentScheduleEditing?
    @State private var deletingID: String?
    @State private var asksAboutCopy = false
    @State private var failure: String?

    private static let recentRuns = 5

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
            ForEach(runs.filter { $0.status == .waitingApproval }) { waitingSection($0) }
            header(agent, lastRun: runs.first)
            actions(agent, running: runs.first { $0.status == .running })
            AgentSchedulesSection(agentID: id, editor: $schedule, failure: $failure)
            memorySection
            runsSection(runs)
            setupSection(agent)
            savingSection(agent)
        }
        .listStyle(.insetGrouped)
        .formSwitches()
        .accessibilityIdentifier("agent.page")
        .navigationTitle(agent.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { menu(agent) }
        }
        .sheet(item: $editing) { AgentFormSheet(agent: $0).presentationSizing(.form) }
        .sheet(item: $schedule) { AgentScheduleSheet(agentID: id, schedule: $0.schedule).presentationSizing(.form) }
        // On the list: on its section, each row would present its own.
        .confirmationDialog(
            "Keep or delete the copy on AnyRouter?", isPresented: $asksAboutCopy, titleVisibility: .visible
        ) {
            Button("Keep the Copy") { stopSaving(deletingCopy: false) }
                .accessibilityIdentifier("agent.saving.keep")
            Button("Delete the Copy", role: .destructive) { stopSaving(deletingCopy: true) }
                .accessibilityIdentifier("agent.saving.delete")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The bot stays on this device either way. If you delete the copy, your other devices lose the bot.")
        }
        .agentDeletion($deletingID) { id in
            attempt {
                try app.agents.delete(id)
                dismiss()
            }
        }
        .failureAlert($failure)
    }

    private func menu(_ agent: AgentInstanceRecord) -> some View {
        Menu {
            Button("Edit", systemImage: "pencil") { editing = agent }
                .accessibilityIdentifier("agent.edit")
            if agent.status == .paused {
                Button("Resume", systemImage: "play.circle") { attempt { try app.agents.resume(id) } }
                    .accessibilityIdentifier("agent.resume")
            } else {
                Button("Pause", systemImage: "pause.circle") { attempt { try app.agents.pause(id) } }
                    .accessibilityIdentifier("agent.pause")
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deletingID = id }
                .accessibilityIdentifier("agent.delete")
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("agent.menu")
    }

    // MARK: - Sections

    private func waitingSection(_ run: AgentInstanceRun) -> some View {
        Section("Waiting for Your Approval") {
            if let summary = run.summary { Text(summary) }
            Button("Review", systemImage: "hand.raised") { openChat() }
                .accessibilityIdentifier("agent.review")
            Button("Stop Run", systemImage: "stop.circle", role: .destructive) { attempt { try app.agents.stopRun(run.id) } }
                .accessibilityIdentifier("agent.waiting.stop")
        }
    }

    private func header(_ agent: AgentInstanceRecord, lastRun: AgentInstanceRun?) -> some View {
        let status = AgentListLogic.status(
            isPaused: agent.status == .paused, isWaiting: app.agents.waitingAgentIDs.contains(id), lastRun: lastRun,
            nextDue: app.agents.nextDue(for: id))
        return Section {
            ListRow(agent.name, subtitle: AgentListLogic.text(status, now: .now)) { AgentIcon(agent.icon, id: agent.id, size: 52) }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("agent.status")
            if !agent.setup.goal.isEmpty {
                Text(agent.setup.goal).accessibilityIdentifier("agent.goal")
            }
        }
    }

    private func actions(_ agent: AgentInstanceRecord, running: AgentInstanceRun?) -> some View {
        let isPaused = agent.status == .paused
        return Section {
            Button("Open Chat", systemImage: "bubble.left.and.bubble.right") { openChat() }
                .accessibilityIdentifier("agent.open-chat")
            if let running {
                Button("Stop Run", systemImage: "stop.circle", role: .destructive) {
                    attempt { try app.agents.stopRun(running.id) }
                }
                .accessibilityIdentifier("agent.stop")
            } else {
                Button("Run Now", systemImage: "play") { run() }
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

    private var memorySection: some View {
        Section {
            NavigationLink(value: AgentRoute.memory(id)) {
                LabeledContent {
                    Text(app.agents.memory(for: id).count, format: .number)
                } label: {
                    Label("Memory", systemImage: "brain")
                }
            }
            .accessibilityIdentifier("agent.memory")
        }
    }

    private func runsSection(_ runs: [AgentInstanceRun]) -> some View {
        Section("Runs") {
            if runs.isEmpty {
                Text("No runs yet").foregroundStyle(.secondary).accessibilityIdentifier("agent.runs.empty")
            }
            ForEach(runs.prefix(Self.recentRuns)) { run in
                NavigationLink(value: AgentRoute.run(agentID: id, runID: run.id)) { AgentRunRow(run: run) }
                    .accessibilityIdentifier("agent.run.row")
            }
            if runs.count > Self.recentRuns {
                NavigationLink("All Runs", value: AgentRoute.runs(id)).accessibilityIdentifier("agent.runs.all")
            }
        }
    }

    private func setupSection(_ agent: AgentInstanceRecord) -> some View {
        Section {
            LabeledContent("Model", value: AgentFormLogic.modelName(agent.modelRef, in: app.models.models))
            LabeledContent("Tools", value: AgentFormLogic.toolsText(agent.setup.toolNames))
            Button("Edit Bot") { editing = agent }
                .accessibilityIdentifier("agent.edit-row")
        } header: {
            Text("Setup")
        } footer: {
            if !AgentFormLogic.runsInBackground(agent.modelRef), agent.setup.fallbackModelRef == nil {
                Text(AgentFormLogic.localModelNote)
            }
        }
    }

    private func savingSection(_ agent: AgentInstanceRecord) -> some View {
        let isOn = agent.setup.sync
        return Section {
            if isOn || app.account.state.isSignedIn {
                Toggle("Save to AnyRouter", isOn: Binding(get: { isOn }, set: { setSaving($0) }))
                    .accessibilityIdentifier("agent.saving")
            } else {
                AgentSignInButton(failure: $failure) { attempt { try app.agents.startSaving(id) } }
            }
        } footer: {
            Text(AgentFormLogic.savingNote(
                isOn: isOn, isOfAnotherAccount: app.agents.belongsToAnotherAccount(id),
                hasUnsentChanges: app.agents.hasUnsentChanges(id), isTooLarge: app.agents.isTooLargeToSave(id)))
        }
    }

    // MARK: - Actions

    private func openChat() {
        attempt { try shell.select(threadID: app.agents.openThread(for: id), closeSidebar: true) }
    }

    private func run() {
        Task {
            do { try await app.agents.runNow(id) } catch { failure = error.localizedDescription }
        }
    }

    private func setSaving(_ on: Bool) {
        if on {
            attempt { try app.agents.startSaving(id) }
        } else if app.agents.hasServerCopy(id) {
            asksAboutCopy = true
        } else {
            stopSaving(deletingCopy: false)
        }
    }

    private func stopSaving(deletingCopy: Bool) {
        attempt { try app.agents.stopSaving(id, deletingCopy: deletingCopy) }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}

struct AgentSignInButton: View {
    @Binding var failure: String?
    let onSignIn: () -> Void
    @Environment(AppState.self) private var app

    var body: some View {
        Button("Sign in to save this bot to AnyRouter", systemImage: "person.crop.circle") {
            Task {
                do {
                    try await app.account.signIn()
                    // A cancelled sign-in returns without an error.
                    if app.account.state.isSignedIn { onSignIn() }
                } catch {
                    failure = error.localizedDescription
                }
            }
        }
        .accessibilityIdentifier("agent.sign-in")
    }
}
