import Foundation

/// Finds where AnyRouter's viewer draws an artifact, and saves that page for the next open.
struct ArtifactPreviewLoader: Sendable {
    var client = ArtifactsClient()
    var cache = ArtifactPreviewCache.shared

    /// Asked fresh at every open: the address of a private artifact is good for ten minutes.
    func load(_ id: String, tokens: any TokenStoring) async throws -> URL {
        let url = try await client.view(id: id, tokens: tokens)
        await save(url, for: id)
        return url
    }

    /// A page that does not come is not an error here: the web view loads the address itself and shows what went wrong.
    func save(_ url: URL, for id: String) async {
        guard let (data, response) = try? await client.session.data(from: url) else { return }
        if AnyRouterError.status(of: response) == 200 { cache.store(data, for: id) }
    }
}
