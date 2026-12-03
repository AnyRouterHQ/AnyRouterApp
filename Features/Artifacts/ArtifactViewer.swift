import SwiftUI

/// The viewer on its own sheet, for a card in a chat.
struct ArtifactViewerSheet: View {
    let item: ArtifactListItem
    let record: ArtifactRecord?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ArtifactViewer(item: item, record: record)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                }
        }
    }
}

struct ArtifactViewer: View {
    let item: ArtifactListItem
    let record: ArtifactRecord?
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @State private var asksToPublish = false
    @State private var isPublishing = false
    @State private var publishError: String?

    var body: some View {
        content
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // An artifact that is only on AnyRouter has this link as a row. An image, not a Label: the bar hides a
                // Label's title and the accessibility audit reads that as clipped text. The link reads the record, so it
                // shows as soon as a publish ends.
                if let url = record?.url {
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: url) { Image(systemName: "safari") }
                            .accessibilityLabel("Open on AnyRouter")
                            .accessibilityIdentifier("artifacts.open")
                    }
                }
                if let record, record.remoteID == nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        if isPublishing {
                            ProgressView().accessibilityIdentifier("artifacts.publishing")
                        } else {
                            Button { asksToPublish = true } label: { Image(systemName: "icloud.and.arrow.up") }
                                .accessibilityLabel("Publish to AnyRouter")
                                .accessibilityIdentifier("artifacts.publish")
                        }
                    }
                }
                if let shared = ArtifactListLogic.shareURL(item) ?? entryFile {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: shared).accessibilityIdentifier("artifacts.share")
                    }
                }
            }
            .alert("Publish to AnyRouter?", isPresented: $asksToPublish) {
                Button("Publish") { publish() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The files of “\(item.title)” are sent to AnyRouter. The page is private: only you can open it.")
            }
            .alert("Could Not Publish", isPresented: Binding(get: { publishError != nil }, set: { if !$0 { publishError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(publishError ?? "")
            }
    }

    private func publish() {
        guard let record else { return }
        guard app.account.state.isSignedIn else {
            publishError = "Sign in with AnyRouter to publish."
            return
        }
        isPublishing = true
        Task {
            defer { isPublishing = false }
            do {
                try await ArtifactStore(context: context).publish(record, send: app.publishArtifact)
            } catch {
                publishError = error.localizedDescription
            }
        }
    }

    private var entryFile: URL? {
        record.flatMap { ArtifactFiles.shared.url(of: $0.entryPath, in: $0.localID) }
    }

    private var entryText: String? {
        record.flatMap { ArtifactFiles.shared.data(of: $0.entryPath, in: $0.localID) }.map { String(decoding: $0, as: UTF8.self) }
    }

    @ViewBuilder
    private var content: some View {
        if let record {
            if let file = entryFile, let text = entryText {
                switch ArtifactListLogic.preview(record.kind) {
                case .web:
                    ArtifactWebView(file: file, folder: ArtifactFiles.shared.folder(of: record.localID))
                case .markdown:
                    ScrollView {
                        MarkdownReply(text: text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .accessibilityIdentifier("artifacts.viewer.text")
                case .source:
                    ScrollView {
                        Text(text)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .accessibilityIdentifier("artifacts.viewer.source")
                }
            } else {
                ContentUnavailableView(
                    "Files Not Found", systemImage: "questionmark.folder",
                    description: Text("This artifact's files are no longer on this device."))
            }
        } else {
            Form {
                LabeledContent("Kind", value: ArtifactListLogic.kindName(item.kind))
                LabeledContent("Visibility", value: ArtifactListLogic.visibilityName(item))
                LabeledContent("Updated", value: item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                if let url = item.url {
                    Section {
                        Link(destination: url) { Label("Open on AnyRouter", systemImage: "safari") }
                            .accessibilityIdentifier("artifacts.open.row")
                    } footer: {
                        Text("This artifact is on AnyRouter only. Its page opens in your browser.")
                    }
                }
            }
            .accessibilityIdentifier("artifacts.viewer.remote")
        }
    }
}
