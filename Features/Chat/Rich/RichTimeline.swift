import SwiftUI

/// Things in the order of time: a trip, a schedule, a history.
struct RichTimeline: View {
    let title: String?
    let entries: [RichCard.Entry]
    let source: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RichCardFrame(title: title, footnote: source) {
            if entries.isEmpty {
                RichPlaceholderRow()
            } else if typeSize.isAccessibilitySize {
                RichRows(items: entries) { _, entry in
                    VStack(alignment: .leading, spacing: 2) {
                        if let when = entry.when { Text(when).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
                        words(entry)
                        if let amount = entry.amount { Text(amount) }
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            } else {
                grid
            }
        }
    }

    private var grid: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                if index > 0 { Divider() }
                GridRow {
                    Text(entry.when ?? "").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    words(entry)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: ARTheme.controlSize, alignment: .leading)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([entry.when, entry.title, entry.detail, entry.amount].compactMap { $0 }.joined(separator: ", "))
                    Text(entry.amount ?? "").monospacedDigit()
                        .gridColumnAlignment(.trailing)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func words(_ entry: RichCard.Entry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title)
            if let detail = entry.detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
        }
    }
}
