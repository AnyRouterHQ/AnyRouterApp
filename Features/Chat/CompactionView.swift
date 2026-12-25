import SwiftUI

/// Where a compaction stands in the chat: an open card while it is new, one line after the next question (AC-23). The
/// messages it stands for stay above it.
struct CompactionRow: View {
    let compaction: Compaction
    let chat: ChatViewModel

    var body: some View {
        // Only the newest one is read by the model, so only that one can be undone.
        let isNewest = chat.compactions.last?.id == compaction.id
        let undo: (() -> Void)? = isNewest && chat.phase == .idle ? { undoCompaction() } : nil
        if isNewest, CompactionLogic.isNews(compaction, lastQuestion: chat.messages.last(where: { $0.role == .user })?.createdAt) {
            CompactionCard(compaction: compaction, undo: undo)
        } else {
            CompactionDivider(compaction: compaction, undo: undo)
        }
    }

    private func undoCompaction() {
        chat.undoCompaction()
        AccessibilityNotification.Announcement(String(localized: "Undone. The model reads all messages again.")).post()
    }
}

private struct CompactionCard: View {
    let compaction: Compaction
    let undo: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(CompactionLogic.title(droppedCount: compaction.droppedCount), systemImage: "rectangle.compress.vertical")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("compaction.card")
            if let change = CompactionLogic.change(compaction) {
                Text(change).font(.subheadline).foregroundStyle(.secondary)
            }
            CompactionSummary(text: compaction.summary)
            if let undo { CompactionUndoButton(action: undo) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .cardSurface()
    }
}

struct CompactionDivider: View {
    let compaction: Compaction
    var undo: (() -> Void)?
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { expanded.toggle() } label: {
                TraceRow(symbol: "rectangle.compress.vertical", isExpanded: expanded) {
                    Text("Compacted conversation · \(CompactionLogic.subtitle(droppedCount: compaction.droppedCount))")
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel("Compacted conversation")
            .accessibilityValue(CompactionLogic.subtitle(droppedCount: compaction.droppedCount))
            .accessibilityHint(expanded ? "Hides the summary" : "Shows the summary")
            .accessibilityIdentifier("compaction.divider")
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    CompactionSummary(text: compaction.summary)
                    if let undo { CompactionUndoButton(action: undo) }
                }
                .padding(.leading, TraceRowMetrics.contentInset)
                .padding(.bottom, 8)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: expanded)
    }
}

private struct CompactionSummary: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("compaction.summary")
    }
}

private struct CompactionUndoButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text("Undo").frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
            .buttonStyle(.borderless)
            .accessibilityLabel("Undo compact")
            .accessibilityHint("The model reads all messages again")
            .accessibilityIdentifier("compaction.undo")
    }
}

/// The end of the chat: a compaction runs, or the next answer starts with one (AC-24).
struct CompactionNotice: View {
    let chat: ChatViewModel

    var body: some View {
        if chat.phase == .compacting {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(chat.statusNote ?? "").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("compaction.running")
        } else if chat.compactsNext, chat.canCompact {
            HStack(spacing: 8) {
                Label(CompactionLogic.notice(fraction: chat.contextFraction), systemImage: "gauge.with.dots.needle.100percent")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { chat.compactConversation() } label: {
                    Text("Now").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Compact now")
                .accessibilityIdentifier("compaction.now")
            }
        }
    }
}

/// Tells the list, and VoiceOver, when the user's own compaction is done. One that comes before an answer leaves the
/// question where it is.
struct CompactionWatcher: View {
    let chat: ChatViewModel
    let onCompacted: (Compaction) -> Void

    var body: some View {
        Color.clear.onChange(of: chat.compactions.map(\.id)) { old, new in
            guard new.count > old.count, !chat.isStreaming, let compaction = chat.compactions.last else { return }
            AccessibilityNotification.Announcement(CompactionLogic.title(droppedCount: compaction.droppedCount)).post()
            onCompacted(compaction)
        }
    }
}
