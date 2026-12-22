import SwiftUI

/// A row that puts a bot into a channel or takes it out.
struct ChannelBotChoice: View {
    let bot: AgentInstanceRecord
    let isChosen: Bool
    let isEnabled: Bool
    let onTap: () -> Void
    @Environment(ModelStore.self) private var models

    var body: some View {
        Button(action: onTap) {
            ListRow(bot.name, subtitle: subtitle) {
                ChannelBotFace(id: bot.id, size: 40, isStill: true)
            } accessory: {
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .disabled(!isEnabled)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("channel.choose.\(bot.id)")
    }

    private var subtitle: String {
        bot.status == .paused ? "Paused" : AgentFormLogic.modelName(bot.modelRef, in: models.models)
    }
}

/// Adds one or more of the user's bots to a channel.
struct ChannelAddBotSheet: View {
    let channelID: String

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: [String] = []
    @State private var isAgreeing = false
    @State private var isAdded = false
    @State private var failure: String?

    var body: some View {
        let members = app.agents.members(of: channelID)
        let others = app.agents.agents.filter { bot in !members.contains { $0.id == bot.id } }
        let room = ChannelLimits.members.upperBound - members.count - chosen.count
        NavigationStack {
            List {
                Section {
                    ForEach(others, id: \.id) { bot in
                        let isChosen = chosen.contains(bot.id)
                        ChannelBotChoice(bot: bot, isChosen: isChosen, isEnabled: isChosen || room > 0) {
                            if isChosen { chosen.removeAll { $0 == bot.id } } else { chosen.append(bot.id) }
                        }
                    }
                } footer: {
                    Text(others.isEmpty
                        ? "All your bots are here. Make another one in Bots first."
                        : "It reads what is written from now on. A channel has room for \(ChannelLimits.members.upperBound) bots.")
                }
            }
            .listStyle(.insetGrouped)
            .accessibilityIdentifier("channel.add")
            .navigationTitle("Add a Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }.accessibilityIdentifier("channel.add.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", role: .confirm) { if cloudNames.isEmpty { add() } else { isAgreeing = true } }
                        .disabled(chosen.isEmpty)
                        .accessibilityIdentifier("channel.add.save")
                }
            }
        }
        .sheet(isPresented: $isAgreeing, onDismiss: { if isAdded { dismiss() } }) {
            ChannelAgreementSheet(names: cloudNames) {
                try save(canSeeEarlier: $0)
                isAdded = true
            }
        }
        .failureAlert($failure)
    }

    private var cloudNames: [String] { chosen.filter { app.agents.isInCloud($0) }.map { app.agents.botName($0) } }

    private func add() {
        do {
            try save(canSeeEarlier: false)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func save(canSeeEarlier: Bool) throws {
        let left = app.agents.members(of: channelID).map(\.id)
        let hadLead = app.agents.channel(channelID).map { left.contains($0.leadID) } ?? false
        try app.agents.editChannel(channelID) { draft in
            for id in chosen {
                let isCloud = app.agents.isInCloud(id)
                draft.members[id] = ChannelMember(since: .now, canSeeEarlier: isCloud && canSeeEarlier, allowsCloud: isCloud)
            }
            // The one that led is gone, so the first bot that is there leads. The page of a bot changes it.
            if !hadLead { draft.leadID = left.first ?? chosen.first }
        }
        if !hadLead { try app.resumeChannel(channelID) }
    }
}

/// The agreement for bots whose model is in the cloud, for one channel.
struct ChannelAgreementSheet: View {
    let names: [String]
    let onAllow: (_ canSeeEarlier: Bool) throws -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var canSeeEarlier = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let note = ChannelFormLogic.cloudNote(names) { Text(note).accessibilityIdentifier("channel.agreement.note") }
                } footer: {
                    if !settings.cloudSharingAccepted { Text(CloudConsentLogic.message) }
                }
                Section {
                    Toggle("Also send earlier messages", isOn: $canSeeEarlier).accessibilityIdentifier("channel.agreement.earlier")
                } footer: {
                    Text("When this is off, only what is written from now on goes there.")
                }
            }
            .accessibilityIdentifier("channel.agreement")
            .bottomActionBar(id: "channel.agreement.allow", isEnabled: true, action: allow) {
                Text(CloudConsentLogic.allowTitle)
            } accessory: {
                EmptyView()
            }
            .navigationTitle("Works in the Cloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now", role: .cancel) { dismiss() }.accessibilityIdentifier("channel.agreement.cancel")
                }
            }
        }
        .presentationSizing(.form)
        .failureAlert($failure)
    }

    private func allow() {
        do {
            try onAllow(canSeeEarlier)
            settings.cloudSharingAccepted = true
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Changes the name and the topic of a channel. Nothing is stored before Save.
struct ChannelFormSheet: View {
    private let channelID: String
    private let original: ChannelDraft

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var topic: String
    @State private var asksToDiscard = false
    @State private var failure: String?

    init(channel: ChannelRecord) {
        channelID = channel.id
        original = ChannelDraft(channel)
        _name = State(initialValue: channel.name)
        _topic = State(initialValue: channel.topic)
    }

    private var hasChanges: Bool { name != original.name || topic != original.topic }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $name).accessibilityIdentifier("channel-form.name")
                }
                Section("What is it about?") {
                    TextField("Its topic", text: $topic, axis: .vertical)
                        .lineLimit(2...8)
                        .accessibilityIdentifier("channel-form.topic")
                }
            }
            .accessibilityIdentifier("channel-form")
            .navigationTitle("Edit Channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { if hasChanges { asksToDiscard = true } else { dismiss() } }
                        .accessibilityIdentifier("channel-form.cancel")
                        .confirmationDialog("Discard your changes?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                            Button("Discard Changes", role: .destructive) { dismiss() }
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { save() }
                        .disabled(name.allSatisfy(\.isWhitespace))
                        .accessibilityIdentifier("channel-form.save")
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .failureAlert($failure)
    }

    private func save() {
        do {
            try app.agents.editChannel(channelID) { ($0.name, $0.topic) = (name, topic) }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
