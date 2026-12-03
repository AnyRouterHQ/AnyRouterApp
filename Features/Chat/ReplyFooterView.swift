import SwiftUI

/// The row under a finished reply: a line of large outline icons (copy, share, read aloud, regenerate), then under it
/// a quiet line of text ("Haiku 4.5 · $0.0012 · 42 tok/s") and the sources the answer drew on. The line opens a sheet with every detail; the
/// sources open a list. The reply's long-press menu has Read Aloud and Copy Reply too. What shows, and in which order, comes from `ReplyFooter`. The text line stays one
/// line and scrolls sideways when it is wider than the screen.
struct ReplyFooterRow: View {
    let message: MessageRecord
    let footer: ReplyFooter
    var onRegenerate: () -> Void

    @Environment(AppState.self) private var app

    @State private var showsSources = false
    @State private var showsDetails = false
    @State private var showsMemories = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Icons on their own line, so a bigger icon never squeezes or truncates the text under it.
            HStack(spacing: 0) { actions }
            // When this line is wider than the screen it scrolls sideways; it never wraps.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    summary
                    sourcesButton
                    memoriesButton
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .sheet(isPresented: $showsSources) { SourcesSheet(sources: footer.sources) }
        .sheet(isPresented: $showsMemories) { MemoriesUsedSheet(hits: message.memoryHits) }
        .sheet(isPresented: $showsDetails) {
            if let details = footer.details { ReplyDetailsSheet(details: details) }
        }
    }

    @ViewBuilder
    private var actions: some View {
        ForEach(footer.actions, id: \.self) { action in
            switch action {
            case .copy:
                // The whole reply; a long press on the reply selects any part of it in place.
                FooterCopyButton(text: message.content)
                    .accessibilityIdentifier("reply.copy")
            case .share:
                ShareLink(item: message.content) {
                    FooterIcon(name: "square.and.arrow.up")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                .hoverEffect(.highlight)
                .accessibilityLabel("Share")
                .accessibilityIdentifier("reply.share")
            case .readAloud:
                let reading = app.speaker.speakingID == message.id
                Button { app.speaker.toggle(messageID: message.id, text: message.content, hub: app.voice) } label: {
                    FooterIcon(name: reading ? "stop.circle" : "speaker.wave.2")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                .hoverEffect(.highlight)
                .accessibilityLabel(reading ? "Stop reading" : "Read aloud")
                .accessibilityIdentifier("reply.readAloud")
            case .regenerate:
                Button(action: onRegenerate) {
                    FooterIcon(name: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                .hoverEffect(.highlight)
                .accessibilityLabel("Regenerate")
                .accessibilityIdentifier("reply.regenerate")
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        if footer.hasDetails {
            Button { showsDetails = true } label: {
                summaryLabel
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: true)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 8)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityHint("Shows all the details of this reply")
            .accessibilityIdentifier("response-details")
        } else if footer.summary.line != nil || footer.summary.showsAppleLogo {
            summaryLabel
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
        }
    }

    /// Apple Foundation shows the Apple logo, not the word Apple.
    private var summaryLabel: some View {
        let summary = footer.summary
        return HStack(spacing: 4) {
            if summary.showsAppleLogo {
                Image(systemName: "apple.logo")
                    .font(.body)
                    .accessibilityLabel(summary.model == "Apple Cloud" ? "Apple Foundation, cloud" : "Apple Foundation")
            }
            if let text = summary.lineWithoutAppleWord {
                Text(text)
            }
        }
    }

    @ViewBuilder
    private var sourcesButton: some View {
        if let sourcesLabel = footer.sourcesLabel {
            Button { showsSources = true } label: {
                HStack(spacing: 6) {
                    FaviconChain(sources: footer.faviconSources)
                    Text(sourcesLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 4)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel(sourcesLabel)
            .accessibilityHint("Shows the sources")
            .accessibilityIdentifier("reply.sources")
        }
    }

    /// "Used 2 memories": what recall put in front of the question, each with Forget.
    @ViewBuilder
    private var memoriesButton: some View {
        let hits = message.memoryHits
        if !hits.isEmpty {
            Button { showsMemories = true } label: {
                Label(MemoryRecallLogic.usedLabel(hits.count), systemImage: "brain")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minHeight: 44)
                    .padding(.horizontal, 4)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityHint("Shows the memories this reply used")
            .accessibilityIdentifier("reply.memories")
        }
    }
}

/// One footer icon: a regular-weight outline symbol at the large system scale in the primary color, with the 44pt hit
/// area inside the label (a frame outside a borderless button would not grow the button).
private struct FooterIcon: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.title3)
            .fontWeight(.regular)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }
}

/// Copy for the footer. Same action as `CopyButton`, but the footer's own icon style and a plain `square.on.square`
/// symbol, which reads cleaner at this size than the doc stack.
private struct FooterCopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            FooterIcon(name: copied ? "checkmark" : "square.on.square")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .hoverEffect(.highlight)
        .sensoryFeedback(.impact(weight: .light), trigger: copied) { _, now in now }
        .accessibilityLabel("Copy")
    }
}
