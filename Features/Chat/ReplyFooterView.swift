import SwiftUI

/// The row under a finished reply: the action icons (copy, share, read aloud, regenerate), the sources and memories
/// icons when there are any, the model name as a short caption, then a "…" button that opens a sheet with every
/// detail (cost and speed too). All icons share one size and sit on one centre line. At accessibility text sizes, or
/// when the caption would get too narrow, the caption drops to its own line instead of squeezing the icons. The reply's
/// long-press menu has Read Aloud and Copy Reply too. What shows, and in which order, comes from `ReplyFooter`.
struct ReplyFooterRow: View {
    let message: MessageRecord
    let footer: ReplyFooter
    var onRegenerate: () -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var showsSources = false
    @State private var showsDetails = false
    @State private var showsMemories = false

    var body: some View {
        Group {
            if ReplyFooterLayout.preferred(isAccessibilitySize: typeSize.isAccessibilitySize) == .stacked {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    inline
                    stacked
                }
            }
        }
        .sheet(isPresented: $showsSources) { SourcesSheet(sources: footer.sources) }
        .sheet(isPresented: $showsMemories) { MemoriesUsedSheet(hits: message.memoryHits) }
        .sheet(isPresented: $showsDetails) {
            if let details = footer.details { ReplyDetailsSheet(details: details) }
        }
    }

    private var inline: some View {
        HStack(spacing: 0) {
            icons
            caption
                .frame(minWidth: ReplyFooterLayout.minCaptionWidth, idealWidth: ReplyFooterLayout.minCaptionWidth,
                       maxWidth: .infinity, alignment: .leading)
            moreButton
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                icons
                Spacer(minLength: 0)
                moreButton
            }
            caption
                .padding(.bottom, 4)
        }
    }

    /// The actions, then the sources and memories icons, all one size.
    private var icons: some View {
        HStack(spacing: 0) {
            actions
            sourcesButton
            memoriesButton
        }
    }

    /// The model name in caption type. One line with an ellipsis inline; it may wrap when it has its own line.
    @ViewBuilder
    private var caption: some View {
        if footer.showsMore {
            Button { showsDetails = true } label: { captionLabel.frame(minHeight: 44).contentShape(.rect) }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityHint("Shows all the details of this reply")
                .accessibilityIdentifier("response-details")
        } else if footer.caption != nil || footer.summary.showsAppleLogo {
            captionLabel.frame(minHeight: 44)
        }
    }

    /// Apple Foundation shows the Apple logo, not the word Apple.
    private var captionLabel: some View {
        HStack(spacing: 4) {
            if footer.summary.showsAppleLogo {
                Image(systemName: "apple.logo")
                    .font(.caption)
                    .accessibilityLabel(footer.summary.model == "Apple Cloud" ? "Apple Foundation, cloud" : "Apple Foundation")
            }
            if let text = footer.caption {
                Text(text).lineLimit(typeSize.isAccessibilitySize ? nil : 1).truncationMode(.tail)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
    }

    /// The "…" button; the same sheet as a tap on the caption.
    @ViewBuilder
    private var moreButton: some View {
        if footer.showsMore {
            Button { showsDetails = true } label: { FooterIcon(name: "ellipsis") }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                .hoverEffect(.highlight)
                .accessibilityLabel("More")
                .accessibilityHint("Shows all the details of this reply")
                .accessibilityIdentifier("reply.more")
        }
    }

    @ViewBuilder
    private var actions: some View {
        ForEach(footer.actions, id: \.self) { action in
            switch action {
            case .copy:
                // The whole reply; a long press on the reply selects any part of it in place.
                // A plain square.on.square reads cleaner at the footer's size than the doc stack.
                CopyButton(text: message.content, iconFont: .title3, symbol: "square.on.square", tint: .primary)
                    .hoverEffect(.highlight)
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

    /// "Used 2 memories": what recall put in front of the question, each with Forget.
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

