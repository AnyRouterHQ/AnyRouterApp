import Foundation

struct RemoteArtifact: Equatable, Sendable {
    let id: String
    let title: String
    /// Nil for a kind the app has no name for, such as a dashboard.
    let kind: ArtifactKind?
    let visibility: ArtifactVisibility
    let updatedAt: Date
}

/// What a publish sends: the title, the entry and the text of every file.
struct ArtifactUpload: Equatable, Sendable {
    var title: String
    var entryPath: String
    var files: [String: String]
}

struct PublishedArtifact: Equatable, Sendable {
    let id: String
    let version: Int
    let visibility: ArtifactVisibility
}

/// `GET /artifacts`: the signed-in user's live artifacts, newest first
/// (https://anyrouter.dev/docs/api-reference/artifacts, "Read, list and version history").
///
/// The docs give the envelope: `data`, `next_cursor`, and the query `limit` (1 to 100) and `cursor`. They do not give
/// the item, and the OpenAPI file has no schema for it. The item is read from what the endpoint returns to the `anyr`
/// command line tool: `{ "id", "title", "kind", "visibility", "current_version", "url", "created_at", "updated_at",
/// "preview_url", ... }`, with times as `2026-12-03 12:37:40` in UTC. The parser reads the five fields the list shows
/// and ignores the rest, so extra fields do not break it.
struct ArtifactsClient: Sendable {
    var config: AnyRouterConfig = .standard
    var session: URLSession = .shared

    static let pageSize = 100
    /// Stops a cursor that never ends. Ten pages is 1,000 artifacts.
    static let maxPages = 10
    static let refusedText = "AnyRouter did not accept this sign-in for artifacts."

    struct Page: Equatable {
        var items: [RemoteArtifact]
        var nextCursor: String?
    }

    /// Every page, in the server's order. Reads the key from `tokens` and sends it as the app's other AnyRouter calls do.
    /// A refusal is an error to show: it never clears the key or signs the user out.
    func list(tokens: any TokenStoring) async throws -> [RemoteArtifact] {
        guard let key = tokens.token() else { throw AnyRouterError.signedOut }
        var items: [RemoteArtifact] = []
        var cursor: String?
        for _ in 0..<Self.maxPages {
            let page = try await page(after: cursor, key: key)
            items += page.items
            cursor = page.nextCursor
            if cursor == nil { break }
        }
        return items
    }

    private func page(after cursor: String?, key: String) async throws -> Page {
        var query = [URLQueryItem(name: "limit", value: String(Self.pageSize))]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        var request = URLRequest(url: config.baseURL.appending(path: "artifacts").appending(queryItems: query), timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        config.applyHeaders(&request, key: key)
        let (data, response) = try await session.data(for: request)
        try Self.check(response, data)
        return try Self.parse(data)
    }

    /// `POST /artifacts` with the files inline (https://anyrouter.dev/artifacts.md, "Publish one file"). The page is
    /// always private: the app has no other choice to send. Answers `{ "id", "version", "url", "visibility" }`.
    func publish(_ upload: ArtifactUpload, tokens: any TokenStoring) async throws -> PublishedArtifact {
        guard let key = tokens.token() else { throw AnyRouterError.signedOut }
        var request = URLRequest(url: config.baseURL.appending(path: "artifacts"), timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        config.applyHeaders(&request, key: key)
        request.httpBody = try Self.publishBody(upload)
        let (data, response) = try await session.data(for: request)
        try Self.check(response, data)
        return try Self.parsePublished(data)
    }

    /// `POST /artifacts/{id}/view`: the address where AnyRouter's own viewer draws the artifact, the one its web page
    /// frames. The app's key goes in the header of this call only. A private artifact gets an address with a ten-minute
    /// token of the server's own in its path; the app loads it and never logs or shares it. The route is not in the
    /// public guide: it is read from the server's `view.post.ts`, which answers `{ "content_url", "expires_at", ... }`.
    func view(id: String, tokens: any TokenStoring) async throws -> URL {
        guard let key = tokens.token() else { throw AnyRouterError.signedOut }
        let url = config.baseURL.appending(path: "artifacts").appending(path: id).appending(path: "view")
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        config.applyHeaders(&request, key: key)
        let (data, response) = try await session.data(for: request)
        try Self.check(response, data)
        return try Self.parseView(data)
    }

    /// Only an https address is loaded.
    static func parseView(_ data: Data) throws -> URL {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data), let text = root["content_url"]?.string,
              let url = URL(string: text), url.scheme == "https", url.host != nil
        else { throw AnyRouterError.badResponse }
        return url
    }

    private static func check(_ response: URLResponse, _ data: Data) throws {
        let status = AnyRouterError.status(of: response)
        guard (200..<300).contains(status) else {
            let refused = status == 401 || status == 403
            throw AnyRouterError.http(status: status, message: refused ? Self.refusedText : AnyRouterError.message(from: data, status: status))
        }
    }

    static func publishBody(_ upload: ArtifactUpload) throws -> Data {
        let body: [String: Any] = [
            "title": upload.title, "visibility": ArtifactVisibility.private.rawValue, "entry_path": upload.entryPath,
            "files": upload.files.mapValues { ["content": $0] },
        ]
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    /// Needs the id and the version: without them the device could not find its page again. A visibility the app does
    /// not know counts as private.
    static func parsePublished(_ data: Data) throws -> PublishedArtifact {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data), let id = root["id"]?.string, !id.isEmpty,
              id.allSatisfy(isIDCharacter), let version = root["version"]?.number.flatMap({ Int(exactly: $0) })
        else { throw AnyRouterError.badResponse }
        return PublishedArtifact(
            id: id, version: version,
            visibility: root["visibility"]?.string.flatMap(ArtifactVisibility.init(rawValue:)) ?? .private)
    }

    /// A body with no `data` list is a failure, not an empty answer. A row the app cannot read is left out.
    static func parse(_ data: Data) throws -> Page {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data), let rows = root["data"]?.array else {
            throw AnyRouterError.badResponse
        }
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.timeZone = TimeZone.gmt
        dates.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let next = root["next_cursor"]?.string
        return Page(items: rows.compactMap { item(from: $0, dates: dates) }, nextCursor: next == "" ? nil : next)
    }

    /// Needs an id made of letters, digits, `-` and `_` (it becomes part of a link) and a time. A missing title reads
    /// "Untitled", and a visibility the app does not know counts as private, so it is never offered for sharing.
    static func item(from row: JSONValue, dates: DateFormatter) -> RemoteArtifact? {
        guard let id = row["id"]?.string, !id.isEmpty, id.allSatisfy(isIDCharacter),
              let updated = date(row["updated_at"]?.string, dates: dates) ?? date(row["created_at"]?.string, dates: dates)
        else { return nil }
        let title = row["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return RemoteArtifact(
            id: id, title: title.isEmpty ? "Untitled" : title, kind: kind(row["kind"]?.string),
            visibility: row["visibility"]?.string.flatMap(ArtifactVisibility.init(rawValue:)) ?? .private, updatedAt: updated)
    }

    private static func isIDCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }

    static func date(_ raw: String?, dates: DateFormatter) -> Date? {
        guard let raw else { return nil }
        if let date = dates.date(from: raw) { return date }
        return try? Date(raw, strategy: .iso8601)
    }

    /// The server's words for a kind where they differ from the app's. Seen in a real list: html, doc, mermaid, slides,
    /// sheet, whiteboard, react, motion and dashboard. `svg` is a guess for an image.
    private static let kindWords: [String: ArtifactKind] = ["html": .page, "doc": .document, "mermaid": .diagram, "svg": .image]

    static func kind(_ raw: String?) -> ArtifactKind? {
        guard let raw else { return nil }
        if let known = kindWords[raw] { return known }
        return ArtifactKind(rawValue: raw)
    }
}
