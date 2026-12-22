import SwiftUI

/// What a bot works with: its model, its tools and where it is saved.
struct AgentSetupScreen: View {
    let id: String
    let onEdit: (AgentInstanceRecord) -> Void

    @Environment(AppState.self) private var app
    @State private var asksAboutCopy = false
    @State private var failure: String?

    var body: some View {
        if let agent = app.agents.agent(id) {
            List {
                setupSection(agent)
                savingSection(agent)
            }
            .listStyle(.insetGrouped)
            .formSwitches()
            .accessibilityIdentifier("agent-setup")
            .navigationTitle("Setup")
            .navigationBarTitleDisplayMode(.inline)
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
            .failureAlert($failure)
        } else {
            ContentUnavailableView("Bot Deleted", systemImage: AgentFormLogic.defaultSymbol)
        }
    }

    private func setupSection(_ agent: AgentInstanceRecord) -> some View {
        Section {
            LabeledContent("Model", value: AgentFormLogic.modelName(agent.modelRef, in: app.models.models))
            LabeledContent("Tools", value: AgentFormLogic.toolsText(agent.setup.toolNames))
            LabeledContent("Runs a day", value: agent.setup.maxRunsPerDay, format: .number)
            Button("Edit Bot") { onEdit(agent) }
                .accessibilityIdentifier("agent.edit-row")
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
