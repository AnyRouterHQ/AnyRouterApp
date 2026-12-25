import SwiftUI

/// How one answer was made: every step, what it took and what it cost.
struct ChannelRequestScreen: View {
    let id: String
    @Environment(AppState.self) private var app

    var body: some View {
        if let request = app.agents.request(id) {
            let logic = app.agents.card(for: request)
            List {
                Section {
                    ForEach(logic.card.rows) { ChannelPlanRow(row: $0) }
                } footer: {
                    Text(logic.cost).accessibilityIdentifier("channel-request.cost")
                }
            }
            .listStyle(.insetGrouped)
            .accessibilityIdentifier("channel-request")
            .navigationTitle("How It Was Made")
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Work Deleted", systemImage: ChannelFormLogic.symbol)
        }
    }
}

/// The work of one bot for a channel: what it was asked, and its reply with the steps and sources that a chat shows.
struct ChannelWorkScreen: View {
    let taskID: String

    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(ShellModel.self) private var shell
    @State private var failure: String?

    var body: some View {
        if let task = app.agents.task(taskID), let request = app.agents.request(task.requestID) {
            content(task, request)
        } else {
            ContentUnavailableView("Work Deleted", systemImage: ChannelFormLogic.symbol)
        }
    }

    private func content(_ task: ChannelTaskRecord, _ request: ChannelRequestRecord) -> some View {
        let store = app.agents
        let name = store.botName(task.ownerID)
        let state = store.card(for: request).card.rows.first { $0.taskID == taskID }?.state
        let reply = store.chat(ofTask: taskID)?.messages.filter { $0.role == .assistant }.max { $0.createdAt < $1.createdAt }
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    ChannelBotFace(id: task.ownerID, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.headline)
                        if let state { Text(state).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("channel-work.state")
                asked(task, request)
                if let reply {
                    MessageRow(
                        message: reply, isStreamingThis: LiveReplies.shared.ids.contains(reply.id), showsRegenerate: false,
                        onRegenerate: {}, showsDetails: settings.showResponseDetails)
                } else if !task.result.isEmpty {
                    // The chats behind older answers are cleared away, and what came out of them stays.
                    MarkdownReply(text: task.result)
                }
                if app.agents.agent(task.ownerID) != nil {
                    Button("Open Chat with \(name)", systemImage: "bubble.left.and.bubble.right") {
                        shell.openChat(of: task.ownerID, in: app, failure: $failure)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("channel-work.open-chat")
                }
                if let channel = store.channel(request.channelID) {
                    Text("This work belongs to \(channel.name). It is not in the chat with \(name).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical)
            .readableWidth()
        }
        .accessibilityIdentifier("channel-work")
        // Only here can a bot's question be answered while this page covers the channel.
        .safeAreaBar(edge: .bottom, spacing: 0) { PendingApprovalBar(reply: reply) }
        .navigationTitle("\(name)’s Work")
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert($failure)
    }

    private func asked(_ task: ChannelTaskRecord, _ request: ChannelRequestRecord) -> some View {
        let author = task.askedByID.map(app.agents.botName)
        let text = task.instruction.isEmpty ? app.agents.message(request.questionID)?.content ?? "" : task.instruction
        return VStack(alignment: .leading, spacing: 4) {
            Text(author.map { "\($0) asked" } ?? "You asked").font(.subheadline.weight(.semibold))
            Text(text).textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("channel-work.asked")
    }
}
