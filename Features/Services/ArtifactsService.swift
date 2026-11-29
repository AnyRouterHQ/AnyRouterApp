import Foundation

/// AnyRouter Artifacts for the app: publish a local artifact, ship a new version, change who can open it, and read the
/// user's artifacts back. Every call uses the signed-in key; the guide says inference keys work unless their endpoint
/// allow-list leaves out Artifacts (https://anyrouter.dev/artifacts.md, Auth).
protocol ArtifactsService: Sendable {
    func publish(title: String, entryPath: String, files: [String: Data]) async throws -> PublishedArtifact
    func publishVersion(id: String, base: Int, files: [String: Data?]) async throws -> PublishedArtifact
    func setVisibility(id: String, _ visibility: ArtifactVisibility) async throws
    func list(cursor: String?, limit: Int) async throws -> ArtifactPage
    func artifact(id: String) async throws -> RemoteArtifact
    func file(id: String, path: String) async throws -> Data
    /// The entry file of anyone's unlisted or public artifact, or the user's own.
    func download(id: String) async throws -> Data
    func delete(id: String) async throws
}

/// The REST client (https://anyrouter.dev/docs/api-reference/artifacts).
struct AnyRouterArtifacts: ArtifactsService {
    let tokens: any TokenStoring
    var config: AnyRouterConfig = .standard
    var session: URLSession = .shared

    func publish(title: String, entryPath: String, files: [String: Data]) async throws -> PublishedArtifact {
        guard ArtifactsAPILogic.usesFolderFlow(files) else {
            let body = ArtifactsAPILogic.inlineBody(title: title, entryPath: entryPath, files: files)
            return try ArtifactsAPILogic.published(try await send("POST", "artifacts", body: body))
        }
        // Folder flow: open an upload, put each file the server still needs, then commit. A commit whose answer was lost
        // is sent once more: committing twice returns the same version.
        let opened = try await send("POST", "artifacts", body: ArtifactsAPILogic.manifestBody(title: title, entryPath: entryPath, files: files))
        let upload = try ArtifactsAPILogic.upload(opened)
        for missing in upload.missing {
            var request = URLRequest(url: missing.url, timeoutInterval: 120)
            request.httpMethod = "PUT"
            request.httpBody = files[missing.path] ?? Data()
            _ = try await perform(request)
        }
        let commit = "artifacts/uploads/\(upload.id)/commit"
        do {
            return try ArtifactsAPILogic.published(try await send("POST", commit))
        } catch let error where ArtifactsAPILogic.isLost(error) {
            return try ArtifactsAPILogic.published(try await send("POST", commit))
        }
    }

    func publishVersion(id: String, base: Int, files: [String: Data?]) async throws -> PublishedArtifact {
        try ArtifactsAPILogic.published(try await send("POST", "artifacts/\(id)/versions", body: ArtifactsAPILogic.versionBody(base: base, files: files)))
    }

    func setVisibility(id: String, _ visibility: ArtifactVisibility) async throws {
        _ = try await send("PATCH", "artifacts/\(id)", body: ArtifactsAPILogic.visibilityBody(visibility))
    }

    func list(cursor: String?, limit: Int) async throws -> ArtifactPage {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try ArtifactsAPILogic.page(try await send("GET", "artifacts", query: query))
    }

    func artifact(id: String) async throws -> RemoteArtifact {
        try ArtifactsAPILogic.artifact(try await send("GET", "artifacts/\(id)"))
    }

    func file(id: String, path: String) async throws -> Data {
        try await send("GET", "artifacts/\(id)/files/\(path)")
    }

    func download(id: String) async throws -> Data {
        try await send("GET", "artifacts/\(id)/download")
    }

    func delete(id: String) async throws {
        _ = try await send("DELETE", "artifacts/\(id)")
    }

    private func send(_ method: String, _ path: String, body: JSONValue? = nil, query: [URLQueryItem] = []) async throws -> Data {
        var url = config.baseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.jsonString().utf8)
        }
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        guard let key = tokens.token() else { throw AnyRouterError.signedOut }
        var request = request
        AnyRouterEngine(tokens: tokens, config: config, session: session).applyHeaders(&request, key: key)
        let (data, response) = try await session.data(for: request)
        let status = AnyRouterError.status(of: response)
        guard (200..<300).contains(status) else { throw ArtifactsAPILogic.error(status: status, body: data) }
        return data
    }
}
