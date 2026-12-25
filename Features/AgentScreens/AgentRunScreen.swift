import SwiftUI

/// Every run the device keeps of one agent, newest first.
struct AgentRunsScreen: View {
    let agentID: String
    @Environment(AppState.self) private var app

    var body: some View {
        let runs = app.agents.runs(for: agentID)
        List(runs) { run in
            NavigationLink(value: DetailRoute.bots(.run(agentID: agentID, runID: run.id))) { AgentRunRow(run: run) }
                .accessibilityIdentifier("agent.run.row")
        }
        .listStyle(.insetGrouped)
        .overlay {
            if runs.isEmpty {
                ContentUnavailableView(
                    "No runs yet", systemImage: "clock.arrow.circlepath", description: Text("A run starts with Run Now or a schedule."))
            }
        }
        .accessibilityIdentifier("agent-runs")
        .navigationTitle("Runs")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AgentRunScreen: View {
    let agentID: String
    let runID: String

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @State private var failure: String?

    var body: some View {
        if let run = app.agents.runs(for: agentID).first(where: { $0.id == runID }) {
            content(run)
        } else {
            ContentUnavailableView("Run Deleted", systemImage: "clock")
        }
    }

    private func content(_ run: AgentInstanceRun) -> some View {
        List {
            Section {
                AgentRunRow(run: run)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("agent-run.state")
                if let summary = run.summary { Text(summary).textSelection(.enabled) }
                if run.status == .failed {
                    Text(AgentRunTextLogic.explanation(run.failure ?? .other)).accessibilityIdentifier("agent-run.explanation")
                }
            }
            actions(run)
            Section("Details") {
                ForEach(AgentRunTextLogic.fields(of: run, modelName: modelName(run))) { field in
                    LabeledContent(field.label, value: field.value)
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("agent-run")
        .navigationTitle("Run")
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert($failure)
    }

    private func actions(_ run: AgentInstanceRun) -> some View {
        Section {
            switch app.agents.page(of: run) {
            case .task(let task):
                Button("Open Task", systemImage: RootTab.tasks.systemImage) { shell.openTask(task) }
                    .accessibilityIdentifier("agent-run.open-task")
            case .chat:
                Button(run.status == .waitingApproval ? "Answer in Chat" : "Open Chat", systemImage: "bubble.left.and.bubble.right") {
                    shell.openChat(of: agentID, in: app, failure: $failure)
                }
                .accessibilityIdentifier("agent-run.open-chat")
            case nil: EmptyView()
            }
            if !run.status.isFinal {
                Button("Stop Run", systemImage: "stop.circle", role: .destructive) { attempt { try app.agents.stopRun(run.id) } }
                    .accessibilityIdentifier("agent-run.stop")
            } else if run.status != .done, run.agentTaskID == nil {
                Button("Run Again", systemImage: "arrow.clockwise") { app.agents.runNow(agentID, failure: $failure) }
                    .disabled(!app.agents.canRunNow || app.agents.agent(agentID)?.status == .paused)
                    .accessibilityIdentifier("agent-run.again")
            }
        }
    }

    private func modelName(_ run: AgentInstanceRun) -> String? {
        run.modelRef.map { AgentFormLogic.modelName($0, in: app.models.models) }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}
