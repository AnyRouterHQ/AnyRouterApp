import SwiftUI

/// A status line above the composer: tinted glass, a red symbol, primary text and a plain close glyph (no glass inside
/// glass). It sits in the composer's glass container; lane A uses it for errors too.
struct StatusBanner: View {
    let text: String
    /// The one thing that settles it. The words then are its button; Close stays beside them.
    var fix: Fix?
    var onDismiss: () -> Void
    @ScaledMetric(relativeTo: .callout) private var closeSide: CGFloat = 44

    struct Fix {
        let title: LocalizedStringKey
        let action: () -> Void
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                if let fix {
                    Button(action: fix.action) { words(FixLabel(text: text, fix: fix.title)).contentShape(.rect) }.buttonStyle(.plain)
                } else {
                    words(ErrorLabel(text, systemImage: "exclamationmark.triangle.fill"))
                }
            }
            Button(action: onDismiss) {
                Label("Close", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .frame(width: closeSide, height: closeSide)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12)
        .glassEffect(.regular.tint(.red.opacity(0.15)), in: .rect(cornerRadius: ARTheme.radiusLarge))
    }

    private func words(_ label: some View) -> some View {
        label.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
    }
}
