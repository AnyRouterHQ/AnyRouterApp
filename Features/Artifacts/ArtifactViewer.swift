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
    @Environment(\.dismiss) private var dismiss
    @State private var asksToDelete = false
    /// The record is deleted once this page is gone: the page reads it until then.
    @State private var deletesOnClose = false
    @State private var asksToPublish = false
    @State private var isPublishing = false
    @State private var publishError: String?
    @State private var showsSource = false

    /// The row as it is now: a publish from this screen gives the artifact its AnyRouter id after the row was made.
    private var current: ArtifactListItem {
        if let record, record.remoteID != item.remoteID { return ArtifactListLogic.item(record) }
        return item
    }

    var body: some View {
        ArtifactPreviewBody(item: current, record: record, showsSource: showsSource)
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // An image, not a Label: the bar hides a Label's title and the accessibility audit reads that as clipped
                // text.
                if let url = current.url {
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
                if ArtifactListLogic.hasSourceToggle(current) {
                    ToolbarItem(placement: .bottomBar) {
                        Toggle("View Source", isOn: $showsSource)
                            .toggleStyle(.button)
                            .accessibilityIdentifier("artifacts.source")
                    }
                }
                if let title = ArtifactListLogic.deleteTitle(current) {
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) {
                        Button { asksToDelete = true } label: { Image(systemName: "trash") }
                            .accessibilityLabel(title)
                            .accessibilityIdentifier("artifacts.delete")
                    }
                }
            }
            .alert("Delete “\(item.title)”?", isPresented: $asksToDelete) {
                Button("Delete from This Device", role: .destructive) {
                    deletesOnClose = true
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(ArtifactListLogic.deleteMessage(current))
            }
            .onDisappear {
                if deletesOnClose, let record { try? ArtifactStore(context: context).delete(record) }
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
}

/// What the viewer shows under its bar, and what a long press on a row previews: the artifact drawn the way
/// `ArtifactListLogic.preview` says, or its source.
struct ArtifactPreviewBody: View {
    let item: ArtifactListItem
    let record: ArtifactRecord?
    var showsSource = false

    var body: some View {
        if let record {
            if let file = ArtifactFiles.shared.url(of: record.entryPath, in: record.localID),
               let data = ArtifactFiles.shared.data(of: record.entryPath, in: record.localID) {
                local(record, file: file, data: data)
            } else {
                ContentUnavailableView(
                    "Files Not Found", systemImage: "questionmark.folder",
                    description: Text("This artifact's files are no longer on this device."))
            }
        } else if let remoteID = item.remoteID {
            ArtifactRemoteView(remoteID: remoteID, waitingText: ArtifactListLogic.subtitle(item))
        }
    }

    @ViewBuilder
    private func local(_ record: ArtifactRecord, file: URL, data: Data) -> some View {
        let text = String(decoding: data, as: UTF8.self)
        let mode: ArtifactListLogic.Preview = showsSource ? .source : ArtifactListLogic.preview(item)
        switch mode {
        case .web:
            ArtifactWebView(file: file, folder: ArtifactFiles.shared.folder(of: record.localID))
        case .markdown:
            ScrollView {
                MarkdownReply(text: text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .accessibilityIdentifier("artifacts.viewer.text")
        case .table:
            if let tables = ArtifactTableLogic.tabs(from: data) { ArtifactTableView(tables: tables) } else { source(text) }
        case .anyRouter:
            if let remoteID = item.remoteID {
                ArtifactRemoteView(remoteID: remoteID, waitingText: ArtifactListLogic.subtitle(item))
            } else {
                source(text)
            }
        case .source:
            source(text)
        }
    }

    private func source(_ text: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !showsSource, let note = ArtifactListLogic.sourceNote(item) {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
                Text(text)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .accessibilityIdentifier("artifacts.viewer.source")
    }
}
