import SwiftUI

/// The page of a channel: its bots, its limits, and what can be done with it.
struct ChannelPage: View {
    let id: String
    let onEdit: (ChannelRecord) -> Void

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @State private var isAdding = false
    @State private var deletingID: String?
    @State private var failure: String?

    var body: some View {
        if let channel = app.agents.channel(id) {
            content(channel)
        } else {
            ContentUnavailableView("Channel Deleted", systemImage: ChannelFormLogic.symbol)
        }
    }

    private func content(_ channel: ChannelRecord) -> some View {
        List {
            header(channel)
            bots(channel)
            limits(channel)
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("channel.page")
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ChannelActions(
                        app: app, shell: shell, channel: channel, opens: false, onEdit: onEdit, deletingID: $deletingID,
                        failure: $failure)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("channel.menu")
            }
        }
        .sheet(isPresented: $isAdding) { ChannelAddBotSheet(channelID: id).presentationSizing(.form) }
        .channelDeletion($deletingID, failure: $failure) { shell.agentPath = [] }
        .failureAlert($failure)
    }

    private func header(_ channel: ChannelRecord) -> some View {
        Section {
            VStack(spacing: 8) {
                ChannelFaces(ids: channel.memberIDs, size: 88)
                Text(channel.name).font(.headline)
                if !channel.topic.isEmpty { Text(channel.topic).foregroundStyle(.secondary) }
                if channel.status == .paused { Text("Paused").font(.subheadline).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("channel.page.header")
        }
        .listRowBackground(Color.clear)
    }

    private func bots(_ channel: ChannelRecord) -> some View {
        let members = app.agents.members(of: id)
        return Section("Bots") {
            ForEach(members, id: \.id) { bot in
                NavigationLink(value: DetailRoute.bots(.channelMember(channelID: id, botID: bot.id))) {
                    ListRow(bot.name, subtitle: note(bot.id, in: channel)) { ChannelBotFace(id: bot.id, size: 40, isStill: true) }
                }
                .accessibilityIdentifier("channel.member.\(bot.id)")
            }
            if members.count < ChannelLimits.members.upperBound, app.agents.agents.count > members.count {
                Button("Add a Bot", systemImage: "plus") { isAdding = true }
                    .accessibilityIdentifier("channel.add-bot")
            }
        }
    }

    private func limits(_ channel: ChannelRecord) -> some View {
        Section {
            NavigationLink(value: DetailRoute.bots(.channelLimits(id))) {
                LabeledContent("Limits", value: "\(ChannelFormLogic.money(channel.setup.moneyLimitUSD)) a request")
            }
            .accessibilityIdentifier("channel.limits")
            LabeledContent("Used this month", value: ChannelFormLogic.money(app.agents.costThisMonth(of: id)))
        }
    }

    private func note(_ botID: String, in channel: ChannelRecord) -> String? {
        let store = app.agents
        if store.agent(botID)?.status == .paused { return "Paused" }
        if store.isInCloud(botID), channel.setup.members[botID]?.allowsCloud != true { return "Needs your OK for the cloud" }
        return botID == channel.leadID ? "Leads" : nil
    }
}

/// One bot in one channel: what it may read there, and its place.
struct ChannelMemberScreen: View {
    let channelID: String
    let botID: String

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isAgreeing = false
    @State private var asksToRemove = false
    @State private var failure: String?

    var body: some View {
        if let channel = app.agents.channel(channelID), let bot = app.agents.agent(botID), channel.setup.members[botID] != nil {
            content(channel, bot)
        } else {
            ContentUnavailableView("Not in This Channel", systemImage: AgentFormLogic.defaultSymbol)
        }
    }

    private func content(_ channel: ChannelRecord, _ bot: AgentInstanceRecord) -> some View {
        let isLead = channel.leadID == botID
        let whyStays = ChannelFormLogic.whyStays(isLead: isLead, members: app.agents.members(of: channelID).count)
        return List {
            Section {
                VStack(spacing: 8) {
                    AgentFace(agent: bot, size: 88).accessibilityHidden(true)
                    Text(isLead ? "Leads this channel" : "Helps in this channel").font(.headline)
                    if !bot.setup.goal.isEmpty { Text(bot.setup.goal).foregroundStyle(.secondary) }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            Section {
                if app.agents.isInCloud(botID) {
                    Toggle("May use its cloud model", isOn: allowsCloud).accessibilityIdentifier("channel.member.cloud")
                }
                Toggle("May read earlier messages", isOn: member(\.canSeeEarlier)).accessibilityIdentifier("channel.member.earlier")
                Toggle("May use its own memory", isOn: member(\.usesOwnMemory)).accessibilityIdentifier("channel.member.memory")
            } footer: {
                Text("It reads what is new here. It does not see what other bots remember, and it cannot use their tools.")
            }
            Section {
                NavigationLink("Open \(bot.name)", value: DetailRoute.bots(.agent(botID))).accessibilityIdentifier("channel.member.open")
                if !isLead {
                    Button("Make It the Lead") { edit { $0.leadID = botID } }.accessibilityIdentifier("channel.member.lead")
                }
            }
            Section {
                Button("Remove from Channel", role: .destructive) { asksToRemove = true }
                    .disabled(whyStays != nil)
                    .accessibilityIdentifier("channel.member.remove")
                    .confirmationDialog(
                        "Remove \(bot.name) from \(channel.name)?", isPresented: $asksToRemove, titleVisibility: .visible
                    ) {
                        Button("Remove", role: .destructive) { remove() }.accessibilityIdentifier("channel.member.remove.confirm")
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("\(bot.name) stays in your bots. What it found stays in the channel.")
                    }
            } footer: {
                if let whyStays { Text(whyStays) }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("channel.member")
        .navigationTitle(bot.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isAgreeing) {
            ChannelAgreementSheet(names: [bot.name]) { canSeeEarlier in
                try app.agents.editChannel(channelID) {
                    $0.members[botID]?.allowsCloud = true
                    $0.members[botID]?.canSeeEarlier = canSeeEarlier
                }
            }
        }
        .failureAlert($failure)
    }

    /// Turning it on is an agreement of its own. Turning it off ends what the bot is at.
    private var allowsCloud: Binding<Bool> {
        Binding(
            get: { app.agents.channel(channelID)?.setup.members[botID]?.allowsCloud ?? false },
            set: { if $0 { isAgreeing = true } else { edit { $0.members[botID]?.allowsCloud = false } } })
    }

    private func member(_ key: WritableKeyPath<ChannelMember, Bool> & Sendable) -> Binding<Bool> {
        Binding(
            get: { app.agents.channel(channelID)?.setup.members[botID]?[keyPath: key] ?? false },
            set: { isOn in edit { $0.members[botID]?[keyPath: key] = isOn } })
    }

    private func remove() {
        edit { $0.members[botID] = nil }
        if failure == nil { dismiss() }
    }

    private func edit(_ change: (inout ChannelDraft) -> Void) {
        do { try app.agents.editChannel(channelID, change) } catch { failure = error.localizedDescription }
    }
}

/// What a channel may spend, and how often it may be asked.
struct ChannelLimitsScreen: View {
    let id: String
    @Environment(AppState.self) private var app
    @State private var failure: String?

    var body: some View {
        if let setup = app.agents.channel(id)?.setup {
            List {
                Section {
                    Picker("For one request", selection: money) {
                        ForEach(ChannelFormLogic.choices(ChannelFormLogic.moneyLimits, with: setup.moneyLimitUSD), id: \.self) {
                            Text(ChannelFormLogic.money($0)).tag($0)
                        }
                    }
                    .accessibilityIdentifier("channel.limits.money")
                    Picker("Requests a day", selection: daily) {
                        ForEach(ChannelFormLogic.choices(ChannelFormLogic.dailyLimits, with: setup.requestsPerDay), id: \.self) {
                            Text($0.formatted()).tag($0)
                        }
                    }
                    .accessibilityIdentifier("channel.limits.daily")
                } footer: {
                    Text("""
                        When a limit is reached the channel stops and shows what it has. The app knows the cost of a step only at its \
                        end, so it can go a little over.
                        """)
                }
                Section {
                    LabeledContent("Steps for one request", value: "Up to \(ChannelLimits.steps)")
                } footer: {
                    Text("A plan, \(ChannelLimits.parts) tasks and the answer. This is fixed.")
                }
            }
            .listStyle(.insetGrouped)
            .accessibilityIdentifier("channel.limits.page")
            .navigationTitle("Limits")
            .navigationBarTitleDisplayMode(.inline)
            .failureAlert($failure)
        } else {
            ContentUnavailableView("Channel Deleted", systemImage: ChannelFormLogic.symbol)
        }
    }

    private var money: Binding<Double> {
        Binding(
            get: { app.agents.channel(id)?.setup.moneyLimitUSD ?? 0 },
            set: { limit in attempt { try app.agents.editChannel(id) { $0.moneyLimitUSD = limit } } })
    }

    private var daily: Binding<Int> {
        Binding(
            get: { app.agents.channel(id)?.setup.requestsPerDay ?? 0 },
            set: { limit in attempt { try app.agents.setDailyLimit(limit, of: id) } })
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}
