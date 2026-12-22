import SwiftUI

/// One to three numbers that answer the question: side by side, or below each other when they need the room.
struct RichFigures: View {
    let title: String?
    let figures: [RichCard.Figure]
    let source: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RichCardFrame(title: title, footnote: source) {
            if figures.isEmpty {
                RichPlaceholderRow()
            } else if typeSize.isAccessibilitySize {
                column
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) { all }
                    column
                }
            }
        }
    }

    private var column: some View { VStack(alignment: .leading, spacing: 12) { all } }

    private var all: some View {
        ForEach(Array(figures.enumerated()), id: \.offset) { _, figure in
            VStack(alignment: .leading, spacing: 2) {
                Text(figure.value).font(.title2.bold()).monospacedDigit()
                Text(figure.label).font(.footnote).foregroundStyle(.secondary)
                if let change = figure.change { Text(change).font(.footnote.weight(.semibold)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
