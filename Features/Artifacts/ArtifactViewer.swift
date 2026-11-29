import SwiftData
import SwiftUI

/// An artifact full screen: a page or SVG in a sandboxed web view, Markdown as a reply reads, anything else as highlighted
/// source. Close, Share, and a menu with Publish (or Publish Update), Visibility and Open in Safari.
struct ArtifactViewer: View {
    let record: ArtifactRecord
    var files: ArtifactFiles = .shared
    /// Off for someone else's artifact opened from a link: it can only open in Safari.
    var allowsPublishing = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @State private var working = false
    @State private var failure: String?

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
                    if allowsPublishing, let publisher {
                        ToolbarItem(placement: .primaryAction) { menu(publisher) }
                    } else if !allowsPublishing, let url = record.url {
                        ToolbarItem(placement: .primaryAction) {
                            Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
                        }
                    }
                }
                .alert("Couldn't finish", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(failure ?? "")
                }
        }
    }

    private var publisher: ArtifactPublisher? {
        app.artifacts.map { ArtifactPublisher(context: context, service: $0, files: files) }
    }

    /// A row from the user's published list has no local files, so it has nothing to publish.
    private var hasLocalFiles: Bool { files.data(of: record.entryPath, in: record.localID) != nil }

    private func menu(_ publisher: ArtifactPublisher) -> some View {
        Menu {
            if hasLocalFiles {
                Button(record.remoteID == nil ? "Publish" : "Publish Update", systemImage: "icloud.and.arrow.up") {
                    run { try await publisher.publish(record) }
                }
                .accessibilityIdentifier("artifact.publish")
            }
            if record.remoteID != nil {
                Picker("Visibility", systemImage: "eye", selection: Binding(
                    get: { record.visibility ?? .private },
                    set: { choice in run { try await publisher.setVisibility(record, choice) } })) {
                    ForEach(ArtifactVisibility.allCases, id: \.self) { Text(ArtifactViewerLogic.label(for: $0)).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("artifact.visibility")
                if let url = record.url {
                    Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .disabled(working)
        .accessibilityIdentifier("artifact.menu")
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        working = true
        Task {
            do { try await action() } catch { failure = error.localizedDescription }
            working = false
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
