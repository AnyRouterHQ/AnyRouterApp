import SwiftUI

/// The chat of a channel: the chat screen's own list and composer, with the bots of the channel in place of a model.
struct ChannelScreen: View {
    let id: String

    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(ShellModel.self) private var shell
    @State private var chat: ChatViewModel?
    /// Names this screen to the store of open chats.
    @State private var screenID = UUID()
    @State private var isShown = false
    @State private var failure: String?

    var body: some View {
        if let channel = app.agents.channel(id) {
            Group {
                if let chat { ChannelContent(channel: channel, chat: chat, showsDetails: settings.showResponseDetails) } else { Color.clear }
            }
            .toolbar {
                ToolbarItem(placement: .principal) { header(channel).frame(maxWidth: .infinity, alignment: .leading) }
                    .sharedBackgroundVisibility(.hidden)
            }
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { open() }
            .onDisappear {
                isShown = false
                OpenChatsStore.shared.close(screen: screenID)
            }
            // A call of this channel is asked about in its plan. Any other one would wait behind it unseen.
            .toolApprovalDialog(app.toolApprovals) { _ in !isShown || app.toolApprovals.pending?.request.asker?.channelID == id }
            .failureAlert($failure)
        } else {
            ContentUnavailableView("Channel Deleted", systemImage: ChannelFormLogic.symbol)
        }
    }

    private func header(_ channel: ChannelRecord) -> some View {
        let members = channel.memberIDs
        let place: ChatHeaderLogic.ModelPlace = members.contains { app.agents.isInCloud($0) } ? .cloud : .device
        let line = ChannelListLogic.line(app.agents.facts(of: channel))
        return Button { shell.agentPath.append(.channelPage(id)) } label: {
            ChatHeaderLabel(name: channel.name, line: line, place: place, symbol: "chevron.right") { ChannelFaces(ids: members, size: 36) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(channel.name)
        .accessibilityValue("\(line), \(place.text)")
        .accessibilityHint("Opens the page of this channel")
        .accessibilityIdentifier("chat.channel")
    }

    private func open() {
        isShown = true
        guard let runner = app.channelRunner, let context = app.agents.context else { return }
        do {
            let thread = try app.agents.openChannelThread(for: id)
            chat = OpenChatsStore.shared.open(thread.id, on: screenID) {
                if let chat, chat.id == thread.id, !chat.isDiscarded { return chat }
                return ChatViewModel(
                    thread: thread, context: context, registry: app.registry, settings: settings, models: app.models, drafts: .shared,
                    channel: ChannelChat(id: id, store: app.agents, runner: runner))
            }
            runner.open(id)
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct ChannelContent: View {
    let channel: ChannelRecord
    let chat: ChatViewModel
    let showsDetails: Bool

    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @FocusState private var isTyping: Bool

    var body: some View {
        let notice = app.agents.notice(for: channel, isAgreed: settings.cloudSharingAccepted)
        Group {
            if chat.messages.isEmpty {
                ChannelHello(channel: channel)
            } else {
                ChatMessageList(
                    chat: chat, showsDetails: showsDetails, isTyping: isTyping, endTyping: { isTyping = false }, onFailureAction: { _ in })
                    .id(chat.id)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let notice { ChannelNoticeCard(channel: channel, notice: notice) }
                if notice?.blocks != true {
                    Composer(model: chat, hasModel: true, presets: nil, botName: channel.name, focused: $isTyping)
                }
            }
        }
        .environment(chat)
        .onDisappear { app.speaker.stop() }
    }
}

/// How the channel works, before its first message.
private struct ChannelHello: View {
    let channel: ChannelRecord
    @Environment(AppState.self) private var app

    var body: some View {
        let members = app.agents.members(of: channel.id)
        ScrollView {
            VStack(spacing: 12) {
                ChannelFaces(ids: channel.memberIDs, size: 96)
                Text(channel.name).font(.title2.bold())
                if !channel.topic.isEmpty { Text(channel.topic) }
                if let lead = members.first, lead.id == channel.leadID {
                    Text(ChannelFormLogic.hello(lead: lead.name, others: members.dropFirst().map(\.name))).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("channel.hello")
        }
        .defaultScrollAnchor(.center)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What the channel needs from the user, with the one button that settles it.
private struct ChannelNoticeCard: View {
    let channel: ChannelRecord
    let notice: ChannelNotice

    @Environment(AppState.self) private var app
    @State private var isAdding = false
    /// The bot that the open agreement is about. The notice goes on to the next bot while the sheet closes.
    @State private var agreeing: ChannelMentionLogic.Bot?
    @State private var failure: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .readableWidth()
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("channel.notice")
        .sheet(isPresented: $isAdding) { ChannelAddBotSheet(channelID: channel.id).presentationSizing(.form) }
        .sheet(item: $agreeing) { bot in
            ChannelAgreementSheet(names: [bot.name]) { try agree(bot.id, canSeeEarlier: $0) }
        }
        .failureAlert($failure)
    }

    @ViewBuilder private var content: some View {
        Text(notice.text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
        Group {
            switch notice {
            case .tooFew: Button("Add a Bot") { isAdding = true }
            case .leadGone:
                Menu("Pick a Lead") {
                    ForEach(app.agents.members(of: channel.id), id: \.id) { bot in
                        Button(bot.name) { attempt { try lead(bot.id) } }
                    }
                }
            case .paused: Button("Resume") { attempt { try app.resumeChannel(channel.id) } }
            case .needsAgreement(let id, let name): Button("Review") { agreeing = ChannelMentionLogic.Bot(id: id, name: name) }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityIdentifier("channel.notice.action")
    }

    /// The channel was paused when its lead was deleted.
    private func lead(_ id: String) throws {
        try app.agents.editChannel(channel.id) { $0.leadID = id }
        try app.resumeChannel(channel.id)
    }

    private func agree(_ id: String, canSeeEarlier: Bool) throws {
        try app.agents.editChannel(channel.id) {
            $0.members[id]?.allowsCloud = true
            $0.members[id]?.canSeeEarlier = canSeeEarlier
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}

extension AppState {
    /// What waited in the channel goes on.
    func resumeChannel(_ id: String) throws {
        try agents.resumeChannel(id)
        channelRunner?.open(id)
    }

    /// What goes on in the channel ends now, and nothing starts until it is resumed.
    func pauseChannel(_ id: String) throws {
        channelRunner?.stop(id)
        try agents.pauseChannel(id)
    }
}
