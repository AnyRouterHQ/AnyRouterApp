import SwiftUI

/// Status colors for failures and badges. System colors only. A fit estimate is a quiet secondary line, never a warning:
/// it is a guess, and the phone decides.
enum ModelStatusColor {
    /// A status line that keeps 4.5:1: the colour goes on a symbol, the words stay primary.
    static func line(_ text: String, alert: Color?) -> Text {
        guard let alert else { return Text(text) }
        return Text(Image(systemName: "exclamationmark.triangle.fill")).foregroundStyle(alert)
            + Text(" \(text)").foregroundStyle(.primary)
    }

    static func badge(_ tone: ModelBadge.Tone) -> Color {
        switch tone {
        case .neutral: .secondary
        case .info: ARPalette.tint
        case .success: .green
        case .warning: .orange
        }
    }
}

struct ModelRow: View {
    let entry: LocalModelEntry
    let state: DownloadState
    var isDefault = false
    var note: String?

    @ScaledMetric(relativeTo: .body) private var logoSize: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var progressWidth: CGFloat = 56

    var body: some View {
        ListRow(entry.descriptor.shortName, secondary: secondary) {
            ModelLogo(brand: ModelBrand.resolve(entry.descriptor), size: logoSize)
        } accessory: {
            if isDefault { DefaultBadge() }
            progress
        }
    }

    private var secondary: Text {
        let status = statusParts
        let detail = Text(HubListOptions.detailLine(entry))
        guard let first = status.first else { return detail }
        let line = status.dropFirst().reduce(first) { $0 + Text(" · ") + $1 }
        return detail + Text("\n") + line
    }

    private var statusParts: [Text] {
        var parts: [Text] = []
        if let note { parts.append(Text(note).foregroundStyle(.tint)) }
        if let fit = HubListOptions.rowStatus(entry, device: DeviceName.current) {
            parts.append(Text(fit).foregroundStyle(.secondary))
        }
        parts += entry.badges.map { Text($0.label).foregroundStyle(ModelStatusColor.badge($0.tone)) }
        switch state {
        case .downloading(let progress): parts.append(Text(progressText("Downloading", progress)))
        case .paused(let progress): parts.append(Text(progressText("Paused", progress)))
        case .verifying: parts.append(Text("Verifying"))
        case .failed(let message): parts.append(ModelStatusColor.line(message, alert: .red))
        case .notInstalled, .installed: break
        }
        if entry.isOffCatalog { parts.append(Text(StorageInventoryLogic.offCatalogNote)) }
        if entry.isDeprecated { parts.append(Text("Older model, try \(entry.replacementName ?? "a newer one")")) }
        return parts
    }

    private func progressText(_ label: String, _ progress: Double?) -> String {
        progress.map { "\(label) \(HubLogic.percent($0))" } ?? label
    }

    @ViewBuilder
    private var progress: some View {
        switch state {
        case .downloading(let value?), .paused(let value?):
            // A bar, not the circular style: on iOS that draws a spinner whatever the value, next to "Downloading 42%".
            ProgressView(value: min(max(value, 0), 1))
                .frame(width: progressWidth)
                .accessibilityLabel("Download progress")
        case .downloading(.none), .paused(.none), .verifying:
            ProgressView()
        case .notInstalled, .installed, .failed:
            EmptyView()
        }
    }
}

/// The one button at the end of a model row: Get, Pause or Resume.
struct ModelGetAccessory: View {
    let entry: LocalModelEntry
    let state: DownloadState
    let hub: any ModelHubService

    var body: some View {
        switch state {
        case .notInstalled, .failed:
            if entry.unavailableReason == nil {
                Button { hub.download(entry) } label: {
                    Text("Get")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                // The stock small download capsule; the row around it is the 44 pt target.
                .controlSize(.small)
                .accessibilityLabel("Get \(entry.descriptor.displayName)")
            }
        case .installed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).accessibilityLabel("Installed")
        case .downloading:
            symbolButton("Pause", "pause.circle") { hub.pause(modelID: entry.id) }
        case .paused:
            symbolButton("Resume", "play.circle") { hub.resume(modelID: entry.id) }
        case .verifying:
            EmptyView()
        }
    }

    private func symbolButton(_ verb: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("\(verb) \(entry.descriptor.displayName)", systemImage: symbol)
                .labelStyle(.iconOnly)
                .imageScale(.large)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
    }
}
