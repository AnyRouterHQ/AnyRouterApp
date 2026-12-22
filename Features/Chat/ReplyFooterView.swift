import SwiftUI

/// The quiet row under a reply: Copy, what the reply used (sources, memories), and one menu with everything else.
struct ReplyFooterRow: View {
    let message: MessageRecord
    let footer: ReplyFooter
    var onRegenerate: () -> Void
    var onReport: () -> Void

    @Environment(AppState.self) private var app

    @State private var showsSources = false
    @State private var showsDetails = false
    @State private var showsMemories = false

    var body: some View {
        HStack(spacing: 0) {
            CopyButton(text: message.plainContent, iconFont: .title3, symbol: "square.on.square", tint: .primary)
                .hoverEffect(.highlight)
                .accessibilityIdentifier("reply.copy")
            if isReading { stopReadingButton }
            sourcesButton
            memoriesButton
            moreMenu
        }
        .sheet(isPresented: $showsSources) { SourcesSheet(sources: footer.sources) }
        .sheet(isPresented: $showsMemories) { MemoriesUsedSheet(hits: message.memoryHits) }
        .sheet(isPresented: $showsDetails) {
            if let details = footer.details { ReplyDetailsSheet(details: details) }
        }
    }

    private var isReading: Bool { app.speaker.speakingID == message.id }

    private func toggleReading() {
        app.speaker.toggle(messageID: message.id, text: message.plainContent, hub: app.voice)
    }

    /// Only while this reply is read aloud, so the voice can be stopped without opening the menu.
    private var stopReadingButton: some View {
        Button { toggleReading() } label: { FooterIcon(name: "stop.circle") }
            .buttonStyle(.borderless)
            .foregroundStyle(.primary)
            .hoverEffect(.highlight)
            .accessibilityLabel("Stop reading")
            .accessibilityIdentifier("reply.stopReading")
    }

    private var moreMenu: some View {
        Menu {
            Section {
                ForEach(footer.menu.filter { $0 != .report }, id: \.self) { menuItem($0) }
            } header: {
                if let model = footer.model { Text(model) }
            }
            Section { menuItem(.report) }
        } label: {
            FooterIcon(name: "ellipsis")
        }
        .foregroundStyle(.primary)
        .hoverEffect(.highlight)
        .accessibilityLabel("More")
        .accessibilityHint("Shows what you can do with this reply")
        .accessibilityIdentifier("reply.more")
    }

    @ViewBuilder
    private func menuItem(_ action: ReplyFooter.Action) -> some View {
        switch action {
        case .share:
            ShareLink(item: message.plainContent) { Label("Share", systemImage: "square.and.arrow.up") }
                .accessibilityIdentifier("reply.share")
        case .readAloud:
            Button(isReading ? "Stop Reading" : "Read Aloud", systemImage: isReading ? "stop.circle" : "speaker.wave.2") {
                toggleReading()
            }
            .accessibilityIdentifier("reply.readAloud")
        case .regenerate:
            Button("Regenerate", systemImage: "arrow.clockwise", action: onRegenerate)
                .accessibilityIdentifier("reply.regenerate")
        case .details:
            Button("Details", systemImage: "info.circle") { showsDetails = true }
                .accessibilityIdentifier("response-details")
        case .report:
            Button("Report", systemImage: "flag", action: onReport)
                .accessibilityIdentifier("reply.report")
        }
    }

    @ViewBuilder
    private var sourcesButton: some View {
        if let sourcesLabel = footer.sourcesLabel {
            Button { showsSources = true } label: {
                FaviconChain(sources: footer.faviconSources)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .foregroundStyle(.primary)
            .accessibilityLabel(sourcesLabel)
            .accessibilityHint("Shows the sources")
            .accessibilityIdentifier("reply.sources")
        }
    }

    @ViewBuilder
    private var memoriesButton: some View {
        let hits = message.memoryHits
        if !hits.isEmpty {
            Button { showsMemories = true } label: {
                FooterIcon(name: "brain")
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .foregroundStyle(.primary)
            .accessibilityLabel(MemoryRecallLogic.usedLabel(hits.count))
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

