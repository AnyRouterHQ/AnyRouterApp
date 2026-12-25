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

    /// Only where Apple's cloud model can answer, or an earlier yes can be taken back.
    private var showsAppleCloud: Bool {
        settings.appleCloudAccepted || app.models.models.contains { $0.id == ApplePCCLogic.modelID && $0.isInstalled }
    }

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
                Toggle(CloudConsentLogic.Receiver.anyRouter.switchTitle, isOn: $settings.cloudSharingAccepted)
                    .accessibilityIdentifier("privacy.cloudSharing")
            } footer: {
                Text("Messages to AnyRouter models, and what you run in Decide, go to AnyRouter and the company that runs the model. Off, the app asks again before the next one.")
            }
            if showsAppleCloud {
                Section {
                    Toggle(CloudConsentLogic.Receiver.apple.switchTitle, isOn: $settings.appleCloudAccepted)
                        .accessibilityIdentifier("privacy.appleCloud")
                } footer: {
                    Text("Messages to this model go to Apple's Private Cloud Compute, not to AnyRouter. Off, the app asks again before the next one.")
                }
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
                shell.taskPath = []
                if let id = shell.selectedThreadID { shell.threadDeleted(id) }
            }
        } message: {
            Text(SettingsLogic.deleteConversationsMessage(conversations))
        }
    }
}
