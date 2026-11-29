import SwiftData
import SwiftUI

/// The Artifacts app: what the user's chats made and what they published, newest first. A tap opens one full screen; a
/// published one not yet on this phone is read from AnyRouter first.
struct ArtifactsScreen: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \ArtifactRecord.updatedAt, order: .reverse) private var records: [ArtifactRecord]
    @State private var opened: ArtifactRecord?
    @State private var refreshError: String?

    var body: some View {
        List {
            ForEach(records) { record in
                Button { opened = record } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text(record.title).font(.headline)
                            Text(record.visibility.map(ArtifactViewerLogic.label(for:)) ?? "On this device")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: ArtifactCardLogic.symbol(for: record.kind))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .foregroundStyle(.primary)
                .accessibilityIdentifier("artifacts.row")
                .swipeActions {
                    if record.remoteID == nil {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(record) }
                    }
                }
            }
        }
        .overlay {
            if records.isEmpty {
                ContentUnavailableView("No Artifacts", systemImage: "square.stack",
                                       description: Text("Pages and documents your chats make show here."))
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let refreshError {
                Text(refreshError).font(.footnote).foregroundStyle(.secondary).padding()
            }
        }
        .navigationTitle("Artifacts")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .refreshable { await refresh() }
        .fullScreenCover(item: $opened) { record in
            if let id = record.remoteID, ArtifactFiles.shared.data(of: record.entryPath, in: record.localID) == nil {
                ArtifactLinkViewer(remoteID: id)
            } else {
                ArtifactViewer(record: record)
            }
        }
    }

    private func refresh() async {
        guard let service = app.artifacts else { return }
        do {
            try await ArtifactFetcher(context: context, service: service).refresh()
            refreshError = nil
        } catch {
            refreshError = "Published artifacts could not be loaded. \(error.localizedDescription)"
        }
    }

    private func delete(_ record: ArtifactRecord) {
        ArtifactFiles.shared.delete(record.localID)
        context.delete(record)
        try? context.save()
    }
}

/// An artifact link opened in the app: a spinner while `ArtifactFetcher` reads it, then the viewer, or Safari.
struct ArtifactLinkViewer: View {
    let remoteID: String
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var opened: ArtifactFetcher.Opened?

    var body: some View {
        switch opened {
        case .record(let record)?:
            ArtifactViewer(record: record)
        case .shared(let record)?:
            ArtifactViewer(record: record, files: ArtifactFetcher.linkFiles, allowsPublishing: false)
        case .browser?:
            ProgressView().task {
                if let url = URL(string: "https://anyrouter.dev/a/\(remoteID)") { _ = await UIApplication.shared.open(url) }
                dismiss()
            }
        case nil:
            ProgressView().task {
                guard let service = app.artifacts else {
                    opened = .browser
                    return
                }
                opened = await ArtifactFetcher(context: context, service: service).open(remoteID)
            }
        }
    }
}

/// Wrapped so a full-screen cover can present an artifact id.
struct ArtifactLink: Identifiable, Equatable {
    let id: String
}

extension View {
    /// Opens `https://anyrouter.dev/a/<id>` links tapped in this view in the artifact viewer; other links open as before.
    func opensArtifactLinks(_ link: Binding<ArtifactLink?>) -> some View {
        environment(\.openURL, OpenURLAction { url in
            guard let id = ArtifactLinkLogic.id(from: url) else { return .systemAction }
            link.wrappedValue = ArtifactLink(id: id)
            return .handled
        })
        .fullScreenCover(item: link) { ArtifactLinkViewer(remoteID: $0.id) }
    }
}
