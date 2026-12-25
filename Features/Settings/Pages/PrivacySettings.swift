import SwiftData
import SwiftUI

struct PrivacySettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ShellModel.self) private var shell
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var threads: [ThreadRecord]

    @State private var confirmsDelete = false

    /// The chats that bots work in for a channel are part of its conversation.
    private var conversations: Int { threads.count(where: { $0.taskID == nil }) }

    var body: some View {
        @Bindable var settings = settings
        List {
            Section { Text(LegalPage.Kind.privacy.summary) }
            Section {
                Button(role: .destructive) { confirmsDelete = true } label: {
                    Label("Delete All Conversations", systemImage: "trash")
                }
                .disabled(threads.isEmpty)
                .accessibilityIdentifier("privacy.deleteAll")
            } header: {
                Text("Conversations")
            } footer: {
                Text(SettingsLogic.conversationCountText(conversations))
            }
            Section {
                Toggle("Send messages to cloud models", isOn: $settings.cloudSharingAccepted)
                    .accessibilityIdentifier("privacy.cloudSharing")
            } footer: {
                Text("Messages to AnyRouter models go to AnyRouter and the company that runs the model. Off, the app asks again before the next one. Apple Intelligence (Cloud) is not part of this switch: its messages go to Apple.")
            }
            Section {
                Toggle("Share anonymous diagnostics", isOn: $settings.shareDiagnostics)
                    .disabled(!Diagnostics.isConfigured)
                    .accessibilityIdentifier("privacy.shareDiagnostics")
            } footer: {
                Text(Diagnostics.isConfigured
                    ? "Crash and hang reports and basic usage counts. Never chats, keys or emails. Off until you choose. Turning it on takes effect after the app restarts."
                    : "This build has no remote reporting set up, so nothing is shared. Crash reports stay on this device under Diagnostics.")
            }
            Section {
                Link(destination: LegalPage.Kind.privacy.url) {
                    ListRow("Read the full text on anyrouter.dev", icon: { Image(systemName: "hand.raised") }) { OutboundArrow() }
                }
                .foregroundStyle(.primary)
                .accessibilityHint("Opens in Safari")
            }
        }
        .formSwitches()
        .confirmationDialog("Delete all conversations?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete All Conversations", role: .destructive) {
                ThreadActions.deleteAll(in: context)
                // A bot whose question was in one of the chats does not wait for an answer any more.
                app.agents.settleRuns()
                if let id = shell.selectedThreadID { shell.threadDeleted(id) }
            }
        } message: {
            Text(SettingsLogic.deleteConversationsMessage(conversations))
        }
    }
}
