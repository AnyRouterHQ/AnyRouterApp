import SwiftUI

/// Makes a channel in two short steps: say what it is about, then choose who works on it. Nothing is stored before Create.
struct NewChannelSheet: View {
    let onCreate: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ChannelDraft()
    /// The topic that the name was made from, so a name that the user wrote stays when the topic did not change.
    @State private var readTopic: String?
    @State private var isChecking = false
    @State private var asksToDiscard = false

    private var isEmpty: Bool { draft.topic.allSatisfy(\.isWhitespace) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Our trip to Lisbon in May", text: $draft.topic, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityLabel("What is it about?")
                        .accessibilityIdentifier("new-channel.topic")
                } header: {
                    Text("What is it about?")
                } footer: {
                    Text("A few of your bots work on it together. You ask once and get one answer.")
                }
            }
            .accessibilityIdentifier("new-channel")
            .bottomActionBar(id: "new-channel.next", isEnabled: !isEmpty, action: check) {
                Text("Next")
            } accessory: {
                EmptyView()
            }
            .navigationTitle("New Channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { if isEmpty { dismiss() } else { asksToDiscard = true } }
                        .accessibilityIdentifier("new-channel.cancel")
                        .confirmationDialog("Discard this channel?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                            Button("Discard Channel", role: .destructive) { dismiss() }
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
            }
            .navigationDestination(isPresented: $isChecking) {
                NewChannelCheckScreen(draft: $draft) { id in
                    onCreate(id)
                    dismiss()
                }
            }
        }
        .interactiveDismissDisabled(!isEmpty)
    }

    private func check() {
        if draft.topic != readTopic {
            draft.name = ChannelFormLogic.name(for: draft.topic)
            readTopic = draft.topic
        }
        isChecking = true
    }
}

/// Who works in the channel, and who leads.
private struct NewChannelCheckScreen: View {
    @Binding var draft: ChannelDraft
    let onCreate: (String) -> Void

    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @State private var asksForCloud = false
    @State private var failure: String?

    var body: some View {
        let bots = app.agents.agents
        let chosen = bots.filter { draft.members[$0.id] != nil }
        let cloudNames = chosen.filter { app.agents.isInCloud($0.id) }.map(\.name)
        Form {
            Section("Name") {
                TextField("Name", text: $draft.name).accessibilityIdentifier("new-channel.name")
            }
            Section {
                ForEach(bots, id: \.id) { bot in
                    let isChosen = draft.members[bot.id] != nil
                    ChannelBotChoice(bot: bot, isChosen: isChosen, isEnabled: isChosen || ChannelFormLogic.hasRoom(draft)) {
                        ChannelFormLogic.toggle(bot.id, in: &draft, order: bots.map(\.id), now: .now)
                    }
                }
            } header: {
                Text("Who works on it?")
            } footer: {
                Text(bots.count < ChannelLimits.members.lowerBound
                    ? "A channel needs two bots. Make another bot first."
                    : "Choose \(ChannelLimits.members.lowerBound) to \(ChannelLimits.members.upperBound) bots.")
            }
            if !chosen.isEmpty {
                Section {
                    Picker("Lead", selection: $draft.leadID) {
                        ForEach(chosen, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .accessibilityIdentifier("new-channel.lead")
                } footer: {
                    Text("The lead shares the work and writes the answer.")
                }
            }
            if let note = ChannelFormLogic.cloudNote(cloudNames) {
                Section { Label(note, systemImage: "cloud").accessibilityIdentifier("new-channel.cloud") }
            }
        }
        .accessibilityIdentifier("new-channel-check")
        .bottomActionBar(id: "new-channel.create", isEnabled: ChannelFormLogic.canSave(draft), action: {
            if cloudNames.isEmpty || settings.cloudSharingAccepted { create() } else { asksForCloud = true }
        }) {
            Text("Create Channel")
        } accessory: {
            Text("A request stops at \(ChannelFormLogic.money(draft.moneyLimitUSD)).").font(.subheadline).foregroundStyle(.secondary)
        }
        .navigationTitle("Check Your Channel")
        .navigationBarTitleDisplayMode(.inline)
        .alert(CloudConsentLogic.title, isPresented: $asksForCloud) {
            Button(CloudConsentLogic.allowTitle) {
                settings.cloudSharingAccepted = true
                create()
            }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text(CloudConsentLogic.message)
        }
        .failureAlert($failure)
    }

    /// The note about the cloud stands above Create, so Create agrees to it for the bots in the note.
    private func create() {
        var agreed = draft
        for id in agreed.members.keys where app.agents.isInCloud(id) { agreed.members[id]?.allowsCloud = true }
        do {
            onCreate(try app.agents.createChannel(agreed).id)
        } catch {
            failure = error.localizedDescription
        }
    }
}
