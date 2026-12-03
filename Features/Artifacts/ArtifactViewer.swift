import SwiftUI

/// One artifact, opened from the list. A device artifact shows its entry file; one that is only on AnyRouter shows what
/// the list knows and a link to its page.
struct ArtifactViewer: View {
    let item: ArtifactListItem
    /// The device's record, when the artifact has files here.
    let record: ArtifactRecord?

    var body: some View {
        content
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // An artifact that is only on AnyRouter has this link as a row. An image, not a Label: the bar hides a
                // Label's title and the accessibility audit reads that as clipped text.
                if let url = item.url, record != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: url) { Image(systemName: "safari") }
                            .accessibilityLabel("Open on AnyRouter")
                            .accessibilityIdentifier("artifacts.open")
                    }
                }
                if let shared = ArtifactListLogic.shareURL(item) ?? entryFile {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: shared).accessibilityIdentifier("artifacts.share")
                    }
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
