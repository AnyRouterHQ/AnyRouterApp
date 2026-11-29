import SwiftUI

/// An artifact full screen: a page or SVG in a sandboxed web view, Markdown as a reply reads, anything else as highlighted
/// source. Close and Share in the toolbar.
struct ArtifactViewer: View {
    let record: ArtifactRecord
    var files: ArtifactFiles = .shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(record.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }.accessibilityIdentifier("artifact.close")
                    }
                    if let shared = record.url ?? files.url(of: record.entryPath, in: record.localID) {
                        ToolbarItem(placement: .primaryAction) {
                            ShareLink(item: shared).accessibilityIdentifier("artifact.share")
                        }
                    }
                }
        }
    }

    @ViewBuilder private var content: some View {
        switch ArtifactViewerLogic.renderer(for: record.kind) {
        case .web(let javaScript):
            ArtifactWebView(artifact: record.localID, entryPath: record.entryPath, javaScript: javaScript, files: files)
                .ignoresSafeArea(edges: .bottom)
        case .markdown:
            ScrollView { MarkdownReply(text: source).padding() }
                .accessibilityIdentifier("artifact.markdown")
        case .source:
            ScrollView {
                CodeBlockView(language: (record.entryPath as NSString).pathExtension, content: source).padding()
            }
            .accessibilityIdentifier("artifact.source")
        }
    }

    private var source: String {
        files.data(of: record.entryPath, in: record.localID).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
