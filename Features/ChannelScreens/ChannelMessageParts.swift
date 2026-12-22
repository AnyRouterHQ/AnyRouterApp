import SwiftUI

/// What a message of a channel has around it: the author above an answer, and the work of the bots. While they work it is a
/// card under the question; then it is one line under the answer. Any other chat passes through.
struct ChannelMessageParts: ViewModifier {
    let channel: ChannelChat?
    let message: MessageRecord

    func body(content: Content) -> some View {
        if let channel {
            let request = channel.store.request(of: message)
            VStack(alignment: .leading, spacing: 8) {
                if message.role == .assistant { ChannelAuthorLine(store: channel.store, answer: message) }
                content
                if let request {
                    if request.answerID == message.id {
                        ChannelWorkLine(card: channel.store.card(for: request), requestID: request.id)
                    } else if request.answerID == nil {
                        ChannelPlanCardView(channel: channel, requestID: request.id, logic: channel.store.card(for: request))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
        }
    }
}

private struct ChannelAuthorLine: View {
    let store: AgentStore
    let answer: MessageRecord

    var body: some View {
        HStack(spacing: 8) {
            if let id = answer.authorID { ChannelBotFace(id: id, size: 28, isStill: true) }
            Text(store.author(of: answer)).font(.subheadline.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("channel.author")
    }
}

/// The work behind an answer, folded into one line. A tap opens all of it.
private struct ChannelWorkLine: View {
    let card: ChannelPlanCardLogic
    let requestID: String

    var body: some View {
        if let note = card.note {
            Text(note).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("channel.note")
        }
        if let summary = card.summary {
            NavigationLink(value: AgentRoute.channelRequest(requestID)) {
                HStack(spacing: 8) {
                    ForEach(card.helpers, id: \.self) { ChannelBotFace(id: $0, size: 22, isStill: true) }
                    Text(summary)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows how the answer was made")
            .accessibilityIdentifier("channel.work-line")
        }
    }
}

/// The plan of a request while there is no answer yet, or when there never will be one.
struct ChannelPlanCardView: View {
    let channel: ChannelChat
    let requestID: String
    let logic: ChannelPlanCardLogic

    @Environment(AppState.self) private var app
    @State private var failure: String?

    var body: some View {
        let card = logic.card
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.title).font(.headline)
                Spacer(minLength: 0)
                if card.isBusy {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("channel.plan.title")
            if let detail = card.detail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("channel.plan.detail")
            }
            ForEach(card.rows) { ChannelPlanRow(row: $0) }
            if let asked {
                ToolApprovalCard(request: asked) { app.toolApprovals.resolveCurrent($0) }
            }
            if card.canGoOn {
                Button("Continue", systemImage: "play") {
                    do { try channel.runner.goOn(requestID) } catch { failure = error.localizedDescription }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("channel.plan.continue")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("channel.plan")
        .failureAlert($failure)
    }

    /// The question that a bot of this request waits for.
    private var asked: ToolApprovalRequest? {
        guard logic.request.status == .waitingApproval, let request = app.toolApprovals.pending?.request,
            request.asker?.channelID == channel.id
        else { return nil }
        return request
    }
}

/// One step of a plan. It opens the bot's work once there is some.
struct ChannelPlanRow: View {
    let row: ChannelPlanCard.Row

    var body: some View {
        if let taskID = row.taskID {
            NavigationLink(value: AgentRoute.channelWork(taskID)) { label }
                .buttonStyle(.plain)
                .accessibilityHint("Shows what the bot did")
                .accessibilityIdentifier("channel.step")
        } else {
            label
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("channel.step.waiting")
        }
    }

    private var label: some View {
        HStack(spacing: 12) {
            ChannelBotFace(id: row.botID, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.what).font(.subheadline).multilineTextAlignment(.leading)
                Text(row.state).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            // The words of the row say the same.
            Image(systemName: row.mark.symbol).foregroundStyle(color).accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var color: Color {
        switch row.mark {
        case .failed: .red
        case .needsYou: .orange
        case .waiting, .working, .done, .leftOut, .stopped: .secondary
        }
    }
}
