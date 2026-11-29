import SwiftData
import SwiftUI

/// An artifact a reply made: its kind's symbol, its title and a chevron, on the reply's trace row. A tap opens it full
/// screen. The title is the record's, so an update in a later reply shows here too.
struct ArtifactCard: View {
    @Query private var records: [ArtifactRecord]
    @State private var opened: ArtifactRecord?

    init(id: UUID) {
        _records = Query(filter: #Predicate<ArtifactRecord> { $0.localID == id })
    }

    var body: some View {
        if let record = records.first {
            Button { opened = record } label: {
                TraceRow(symbol: ArtifactCardLogic.symbol(for: record.kind), isExpanded: false) {
                    Text(record.title).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(record.title)
            .accessibilityHint("Opens the artifact")
            .accessibilityIdentifier("artifact.card")
            .fullScreenCover(item: $opened) { ArtifactViewer(record: $0) }
        } else {
            TraceRow(symbol: "doc", isExpanded: false) { Text("Artifact deleted") }
                .accessibilityIdentifier("artifact.card.deleted")
        }
    }
}
