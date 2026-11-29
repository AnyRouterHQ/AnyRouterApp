import SwiftUI

/// An artifact full screen. For now it shows the entry file's source.
struct ArtifactViewer: View {
    let record: ArtifactRecord
    var files: ArtifactFiles = .shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                CodeBlockView(language: (record.entryPath as NSString).pathExtension, content: source)
                    .padding()
                    .accessibilityIdentifier("artifact.source")
            }
            .navigationTitle(record.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.accessibilityIdentifier("artifact.close") }
            }
        }
    }

    private var source: String {
        files.data(of: record.entryPath, in: record.localID).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
