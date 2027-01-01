import SwiftData
import SwiftUI
import UIKit

struct MessageRow: View {
    let message: MessageRecord
    let isStreamingThis: Bool
    let showsRegenerate: Bool
    var onRegenerate: () -> Void
    var showsDetails: Bool
    var loadingModelName: String?
    var statusNote: String?
    var onFailureAction: (ReplyFailure.Action) -> Void
    var canAskCloud: Bool
    /// The bot of a channel that the user wrote this to.
    var addressee: String?
    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @State private var report = ReplyReportPrompt()

    init(message: MessageRecord, isStreamingThis: Bool, showsRegenerate: Bool,
         onRegenerate: @escaping () -> Void, showsDetails: Bool = true,
         loadingModelName: String? = nil, statusNote: String? = nil,
         onFailureAction: @escaping (ReplyFailure.Action) -> Void = { _ in }, canAskCloud: Bool = false,
         addressee: String? = nil) {
        self.addressee = addressee
        self.onFailureAction = onFailureAction
        self.canAskCloud = canAskCloud
        self.loadingModelName = loadingModelName
        self.statusNote = statusNote
        self.showsDetails = showsDetails
        self.message = message
        self.isStreamingThis = isStreamingThis
        self.showsRegenerate = showsRegenerate
        self.onRegenerate = onRegenerate
    }

    var body: some View {
        switch message.role {
        case .user:
            if message.attachments.isEmpty,
               let title = AutomaticPromptLogic.title(of: message.content, authorship: message.authorship) {
                runRow(title)
            } else {
                userRow
            }
        case .assistant: assistantRow
        case .system: EmptyView()
        }
    }

    private func runRow(_ title: String) -> some View {
        Label(title, systemImage: "clock")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("chat.event.run")
    }

    private var userRow: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 8) {
                if message.fromClipboard {
                    Label("From clipboard", systemImage: "doc.on.clipboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("message.clipboard-badge")
                }
                if !message.attachments.isEmpty { MessageAttachments(attachments: message.attachments) }
                if !message.content.isEmpty {
                    userText
                        .font(.body)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(ARPalette.bubble, in: .rect(cornerRadius: ARTheme.radiusBubble))
                }
            }
        }
    }

    private var userText: Text {
        guard let addressee else { return Text(message.content) }
        return Text("\(Text(verbatim: "@" + addressee).bold()) \(Text(verbatim: message.content))")
    }

    /// Remember, Read Aloud and Copy Reply for the long-press menu of the reply text. Values only, so the closures hold no
    /// record: Remember finds the reply again in the container's main context, the one the chat reads.
    private var replyMenu: ReplyMenuActions {
        let id = message.id
        let content = message.plainContent
        let state = app
        let container = context.container
        var remember: (@MainActor @Sendable (String) -> Void)?
        if settings.useMemory && message.thread?.memoryOff != true {
            remember = { selected in
                let context = container.mainContext
                guard let reply = try? context.fetch(FetchDescriptor<MessageRecord>(predicate: #Predicate { $0.id == id })).first else { return }
                try? MemoryStore(context: context).pin(selected, from: reply)
            }
        }
        var reportReply: (@MainActor @Sendable () -> Void)?
        if !isStreamingThis {
            let prompt = report
            reportReply = { prompt.asking = true }
        }
        return ReplyMenuActions(
            isReading: { state.speaker.speakingID == id },
            readAloud: { state.speaker.toggle(messageID: id, text: content, hub: state.voice) },
            copyReply: { UIPasteboard.general.string = content },
            remember: remember,
            report: reportReply)
    }

    private var assistantRow: some View {
        // Body time of an assistant row. The MarkdownUI subtree below builds its layout later, outside this interval.
        let signpost = Perf.signposter.beginInterval("row.assistant")
        defer { Perf.signposter.endInterval("row.assistant", signpost) }
        let steps = message.toolSteps
        let parts = ReplyParts.make(
            reasoning: message.reasoning, steps: steps, content: message.content, isStreaming: isStreamingThis,
            attachments: message.attachments, toolMs: message.metadata?.toolMs)
        let answerStarted = !message.content.isEmpty
        let thinking = parts.contains { if case .activity(let activity) = $0 { activity.isGenerating } else { false } }
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(message.memoryUpdates) { update in MemoryUpdateRow(update: update, message: message) }
            ForEach(message.skillProposals) { proposal in SkillProposalRow(proposal: proposal, message: message) }
            ForEach(parts) { part in
                switch part {
                case .activity(let activity): ActivityRow(activity: activity)
                case .subagent(let subagent): SubagentCard(subagent: subagent)
                case .text(let text):
                    MarkdownReply(text: text).environment(\.replyMenuActions, replyMenu)
                        .environment(\.richReply, RichReplyContext(
                            messageID: message.id, date: message.createdAt, isLive: isStreamingThis, canAnswer: showsRegenerate, steps: steps))
                        .accessibilityActions {
                            if !isStreamingThis {
                                Button("Copy reply") { UIPasteboard.general.string = message.plainContent }
                                if showsRegenerate { Button("Regenerate", action: onRegenerate) }
                                Button("Report reply") { report.asking = true }
                            }
                        }
                case .file(let attachment), .image(let attachment):
                    MessageAttachments(attachments: [attachment], alignment: .leading)
                }
            }
            ForEach(ArtifactListLogic.cardIDs(steps), id: \.self) { ArtifactCard(id: $0) }
            if isStreamingThis || message.appControlData != nil { AppControlCards(reply: message, steps: steps, isStreaming: isStreamingThis) }
            // The model is loading, or has not started the answer, and nothing else on the row says it is working.
            if isStreamingThis && !answerStarted && !thinking && !steps.contains(where: { $0.result == nil }) {
                if let loadingModelName {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Loading \(loadingModelName)…").font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("model-loading")
                } else if let statusNote {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(statusNote).font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("status-note")
                } else {
                    TypingDots()
                        .padding(.vertical, 8)
                }
            }
            if !isStreamingThis, let failure = message.failure {
                ReplyFailureView(
                    failure: failure,
                    plan: ReplyFailureLogic.plan(
                        for: failure.kind, canRetry: showsRegenerate,
                        canAskCloud: canAskCloud && EscalationLogic.isDeviceReply(modelID: message.modelID)),
                    onAction: onFailureAction)
            }
            if let footer = ReplyFooter.make(
                content: message.content, isStreaming: isStreamingThis, showsRegenerate: showsRegenerate,
                showsDetails: showsDetails, requestedName: message.modelName, requestedID: message.modelID,
                metadata: message.metadata, steps: steps,
                reasoningMs: message.reasoning?.durationMs) {
                ReplyFooterRow(message: message, footer: footer, onRegenerate: onRegenerate) { report.asking = true }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .reportReplyDialogs(report, modelID: message.modelID, metadata: message.metadata, send: app.reportReply)
        .onChange(of: isStreamingThis) { wasStreaming, isStreaming in
            guard let text = AccessibilityLogic.replyFinishedAnnouncement(
                wasStreaming: wasStreaming, isStreaming: isStreaming, hasContent: !message.content.isEmpty,
                failed: message.failure != nil) else { return }
            AccessibilityNotification.Announcement(text).post()
        }
    }
}

struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.title2)
            .foregroundStyle(.secondary)
            .symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: !reduceMotion)
            .accessibilityLabel("Thinking")
    }
}
