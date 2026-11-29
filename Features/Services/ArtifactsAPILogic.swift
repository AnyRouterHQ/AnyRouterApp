import CryptoKit
import Foundation

/// An artifact as AnyRouter returns it after a publish: `{id, version, url, visibility}`.
struct PublishedArtifact: Equatable, Sendable {
    var id: String
    var version: Int
    var visibility: ArtifactVisibility
}

/// One of the user's artifacts on AnyRouter, from the list or a read. Fields the server leaves out stay nil or empty.
struct RemoteArtifact: Equatable, Sendable {
    var id: String
    var title: String
    var visibility: ArtifactVisibility?
    var version: Int?
    var entryPath: String?
    var files: [String] = []
}

/// A page of `GET /api/v1/artifacts`, newest first; `nextCursor` asks for the next one.
struct ArtifactPage: Equatable, Sendable {
    var items: [RemoteArtifact]
    var nextCursor: String?
}

/// A refusal from the Artifacts API, by its `error.code` (https://anyrouter.dev/docs/api-reference/artifacts#errors).
enum ArtifactsError: LocalizedError, Equatable {
    /// `409 version_conflict`: someone published `current` first.
    case versionConflict(current: Int?)
    /// `403 account_too_new`: public 24 hours after sign-up; unlisted works until then.
    case accountTooNew
    /// `429 rate_limited`: 20 publishes an hour, 5 public a day.
    case rateLimited
    /// `413`: a size limit; the message names it.
    case tooLarge(String)
    /// `404`: no such artifact, or not the user's.
    case notFound
    case refused(status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .versionConflict(let current):
            "A newer version\(current.map { " (\($0))" } ?? "") was published from somewhere else. Open it, then publish again."
        case .accountTooNew: "New AnyRouter accounts can make an artifact public 24 hours after sign-up. Unlisted works now."
        case .rateLimited: "Too many publishes for now. AnyRouter allows 20 an hour; try again later."
        case .tooLarge(let message): message
        case .notFound: "This artifact is not on AnyRouter, or it is not yours."
        case .refused(_, let message): message
        }
    }
}

/// Request bodies and response parsing for the Artifacts API, apart from the network so every rule is tested.
enum ArtifactsAPILogic {
    /// "An inline publish carries up to 10 MB in total. For more, or for a folder, use the manifest flow."
    static let inlineLimit = 10_000_000

    static func usesFolderFlow(_ files: [String: Data]) -> Bool {
        files.values.reduce(0) { $0 + $1.count } > inlineLimit
    }

    /// `{content, encoding}`: UTF-8 text as it is, anything else as base64.
    static func fileEntry(_ data: Data) -> JSONValue {
        if let text = String(data: data, encoding: .utf8) {
            return .object(["content": .string(text), "encoding": .string("utf8")])
        }
        return .object(["content": .string(data.base64EncodedString()), "encoding": .string("base64")])
    }

    /// A first publish. The app always publishes private: Unlisted and Public are the user's choice in the viewer.
    static func inlineBody(title: String, entryPath: String, files: [String: Data]) -> JSONValue {
        .object(["title": .string(title), "entry_path": .string(entryPath), "visibility": .string(ArtifactVisibility.private.rawValue),
                 "files": .object(files.mapValues(fileEntry))])
    }

    /// The folder flow's opening request: each file's path, size and SHA-256.
    static func manifestBody(title: String, entryPath: String, files: [String: Data]) -> JSONValue {
        let manifest = files.sorted { $0.key < $1.key }.map { path, data -> JSONValue in
            .object(["path": .string(path), "size": .number(Double(data.count)), "sha256": .string(sha256(data))])
        }
        return .object(["title": .string(title), "entry_path": .string(entryPath), "visibility": .string(ArtifactVisibility.private.rawValue),
                        "manifest": .array(manifest)])
    }

    /// A new version on `base`: listed files are added or replaced, nil removes a path, the rest stay.
    static func versionBody(base: Int, files: [String: Data?]) -> JSONValue {
        .object(["base_version": .number(Double(base)), "files": .object(files.mapValues { $0.map(fileEntry) ?? .null })])
    }

    static func visibilityBody(_ visibility: ArtifactVisibility) -> JSONValue {
        .object(["visibility": .string(visibility.rawValue)])
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func published(_ data: Data) throws -> PublishedArtifact {
        guard let root = JSONValue.parse(String(decoding: data, as: UTF8.self)), let id = root["id"]?.string,
              let version = root["version"]?.number, let visibility = root["visibility"]?.string.flatMap(ArtifactVisibility.init(rawValue:))
        else { throw AnyRouterError.badResponse }
        return PublishedArtifact(id: id, version: Int(version), visibility: visibility)
    }

    /// The folder flow's answer: the upload id and where to put each file the server still needs.
    static func upload(_ data: Data) throws -> (id: String, missing: [(path: String, url: URL)]) {
        guard let root = JSONValue.parse(String(decoding: data, as: UTF8.self)), let id = root["upload_id"]?.string,
              let missing = root["missing"]?.array else { throw AnyRouterError.badResponse }
        let puts = missing.compactMap { item -> (path: String, url: URL)? in
            guard let path = item["path"]?.string, let url = item["put_url"]?.string.flatMap(URL.init(string:)) else { return nil }
            return (path, url)
        }
        guard puts.count == missing.count else { throw AnyRouterError.badResponse }
        return (id, puts)
    }

    static func page(_ data: Data) throws -> ArtifactPage {
        guard let root = JSONValue.parse(String(decoding: data, as: UTF8.self)), let items = root["data"]?.array else {
            throw AnyRouterError.badResponse
        }
        return ArtifactPage(items: items.compactMap(remote), nextCursor: root["next_cursor"]?.string)
    }

    static func artifact(_ data: Data) throws -> RemoteArtifact {
        guard let root = JSONValue.parse(String(decoding: data, as: UTF8.self)), let artifact = remote(root) else {
            throw AnyRouterError.badResponse
        }
        return artifact
    }

    /// The read's shape is not spelled out in the docs ("metadata, the current version and its file list"), so this takes
    /// `version` or `current_version`, and files as paths or as objects with a `path`. The live check (U8) reads the real one.
    static func remote(_ value: JSONValue) -> RemoteArtifact? {
        guard let id = value["id"]?.string else { return nil }
        let version = (value["version"] ?? value["current_version"])?.number.map { Int($0) }
        let files = value["files"]?.array?.compactMap { $0.string ?? $0["path"]?.string } ?? []
        return RemoteArtifact(
            id: id, title: value["title"]?.string ?? "Untitled", visibility: value["visibility"]?.string.flatMap(ArtifactVisibility.init(rawValue:)),
            version: version, entryPath: value["entry_path"]?.string, files: files)
    }

    /// A folder commit whose answer never came (no connection, or a server error) is sent again: "Committing twice returns
    /// the same version."
    static func isLost(_ error: any Error) -> Bool {
        if error is URLError { return true }
        if case .refused(let status, _)? = error as? ArtifactsError { return status >= 500 }
        return false
    }

    /// `{ "error": { "code", "message", "current_version" } }` as an error the app can act on.
    static func error(status: Int, body: Data) -> ArtifactsError {
        let error = JSONValue.parse(String(decoding: body, as: UTF8.self))?["error"]
        switch (status, error?["code"]?.string) {
        case (409, "version_conflict"): return .versionConflict(current: error?["current_version"]?.number.map { Int($0) })
        case (403, "account_too_new"): return .accountTooNew
        case (429, _): return .rateLimited
        case (413, _): return .tooLarge(AnyRouterError.message(from: body, status: status))
        case (404, _): return .notFound
        default: return .refused(status: status, message: AnyRouterError.message(from: body, status: status))
        }
    }
}
