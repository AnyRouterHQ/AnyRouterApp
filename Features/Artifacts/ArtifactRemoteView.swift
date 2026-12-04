import SwiftUI

/// An artifact drawn by AnyRouter's viewer, inside the app. The page saved at the last open shows at once, in the
/// device-only web view. The live page takes its place when it has loaded.
struct ArtifactRemoteView: View {
    let remoteID: String
    let waitingText: String
    @Environment(AppState.self) private var app
    @State private var saved: URL?
    @State private var live: URL?
    @State private var liveIsUp = false
    @State private var problem: String?

    private let cache = ArtifactPreviewCache.shared

    var body: some View {
        ZStack {
            if let saved, let folder = cache.folder(of: remoteID), !liveIsUp {
                ArtifactWebView(file: saved, folder: folder)
            }
            if let live {
                ArtifactLivePage(url: live, onLoaded: { liveIsUp = true }, onFailed: { fail("The page did not load.") })
                    .opacity(liveIsUp ? 1 : 0)
            }
            if saved == nil, !liveIsUp {
                if let problem {
                    ContentUnavailableView(
                        "Can't Show This Artifact", systemImage: "exclamationmark.triangle", description: Text(problem))
                        .accessibilityIdentifier("artifacts.viewer.failed")
                } else {
                    ProgressView(waitingText).accessibilityIdentifier("artifacts.viewer.loading")
                }
            }
        }
        .task {
            saved = cache.page(of: remoteID)
            do {
                live = try await app.loadArtifactPreview(remoteID)
            } catch {
                if !Task.isCancelled { fail(error.localizedDescription) }
            }
        }
    }

    private func fail(_ text: String) {
        if problem == nil { problem = text }
    }
}
