import SwiftData
import SwiftUI

/// The card under a reply for an artifact it made or changed. It opens the viewer the Artifacts list opens. An artifact
/// the user deleted since has no card.
struct ArtifactCard: View {
    @Query private var records: [ArtifactRecord]
    @State private var isOpen = false

    init(id: UUID) {
        _records = Query(filter: #Predicate<ArtifactRecord> { $0.localID == id })
    }

    var body: some View {
        if let record = records.first {
            let item = ArtifactListLogic.item(record)
            Button { isOpen = true } label: {
                Label {
                    VStack(alignment: .leading) {
                        Text(item.title).font(.headline)
                        Text(ArtifactListLogic.subtitle(item)).font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: ArtifactListLogic.symbol(item.kind))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("artifact.card.\(item.id)")
            .sheet(isPresented: $isOpen) {
                ArtifactViewerSheet(item: item, record: record).presentationSizing(.page)
            }
        }
    }
}
