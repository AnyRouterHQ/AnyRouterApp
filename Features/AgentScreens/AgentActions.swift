import SwiftUI

/// What can be done with a bot, for the menu of its row, the menu of its page and VoiceOver. It takes what it needs as
/// values, because the content of `accessibilityActions` is not sure to have the environment.
struct AgentActions: View {
    let app: AppState
    let shell: ShellModel
    let agent: AgentInstanceRecord
    /// The bot's page has these as rows of its own.
    var opensAndRuns = true
    let onEdit: (AgentInstanceRecord) -> Void
    @Binding var deletingID: String?
    @Binding var failure: String?

    var body: some View {
        let isPaused = agent.status == .paused
        if opensAndRuns {
            Button("Open Chat", systemImage: "bubble.left.and.bubble.right") { shell.openChat(of: agent.id, in: app, failure: $failure) }
            // Left out where it could not start. The page says why.
            if app.agents.canRunNow, !isPaused {
                Button("Run Now", systemImage: "play") { app.agents.runNow(agent.id, failure: $failure) }
            }
        }
        Button("Edit", systemImage: "pencil") { onEdit(agent) }
            .accessibilityIdentifier("agent.edit")
        Button("Duplicate", systemImage: "plus.square.on.square") {
            attempt { try shell.openAgents([.agent(app.agents.duplicate(agent.id).id)]) }
        }
        .accessibilityIdentifier("agent.duplicate")
        Button(isPaused ? "Resume" : "Pause", systemImage: isPaused ? "play.circle" : "pause.circle") {
            attempt { try isPaused ? app.agents.resume(agent.id) : app.agents.pause(agent.id) }
        }
        .accessibilityIdentifier(isPaused ? "agent.resume" : "agent.pause")
        Section {
            Button("Delete", systemImage: "trash", role: .destructive) { deletingID = agent.id }
                .accessibilityIdentifier("agent.delete")
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}

extension ShellModel {
    /// The bot's own chat, made on first use. The shell knows whose it is and opens it in Bots.
    func openChat(of agentID: String, in app: AppState, failure: Binding<String?>) {
        do {
            try select(threadID: app.agents.openThread(for: agentID), closeSidebar: true)
        } catch {
            failure.wrappedValue = error.localizedDescription
        }
    }
}

extension AgentStore {
    func runNow(_ id: String, failure: Binding<String?>) {
        Task {
            do { try await runNow(id) } catch { failure.wrappedValue = error.localizedDescription }
        }
    }
}
