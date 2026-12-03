import SwiftUI

struct ChatEventRow: View {
    let event: ChatEvent

    var body: some View {
        if case .compacted(let compaction) = event.kind {
            CompactionDivider(compaction: compaction)
        } else if let text = event.kind.text {
            HStack(spacing: 12) {
                Divider()
                Label(text, systemImage: event.kind.symbol)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityIdentifier("chat.event.\(event.kind.key)")
        }
    }
}
