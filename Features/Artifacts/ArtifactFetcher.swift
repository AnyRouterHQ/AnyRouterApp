import Foundation
import SwiftData

/// Reads the user's artifacts back from AnyRouter: the list, and an artifact's files to show it on the phone. Someone else's
/// unlisted or public artifact comes as its entry file only (`/download`), shown without a record.
@MainActor
final class ArtifactFetcher {
    /// What a link opens.
    enum Opened {
        /// One of the user's artifacts, with its files on the phone.
        case record(ArtifactRecord)
        /// Someone else's page or SVG: a record kept out of the store, its entry in `linkFiles`.
        case shared(ArtifactRecord)
        /// Neither could be read: the link opens in Safari.
        case browser
    }

    /// Where shared entries go: a cache, since they belong to someone else.
    static let linkFiles = ArtifactFiles(root: URL.cachesDirectory.appending(path: "ArtifactLinks", directoryHint: .isDirectory))

    private let context: ModelContext
    private let service: any ArtifactsService
    private let files: ArtifactFiles
    private let linkFiles: ArtifactFiles

    init(context: ModelContext, service: any ArtifactsService, files: ArtifactFiles = .shared, linkFiles: ArtifactFiles = ArtifactFetcher.linkFiles) {
        self.context = context
        self.service = service
        self.files = files
        self.linkFiles = linkFiles
    }

    /// The user's published artifacts into the list. A new one is a row without files until it is opened; a row seen only in
    /// the list goes when the artifact is gone from AnyRouter. "Artifacts per account: 100", so a few pages at most.
    func refresh() async throws {
        var remote: [RemoteArtifact] = []
        var cursor: String?
        repeat {
            let page = try await service.list(cursor: cursor, limit: 100)
            remote += page.items
            cursor = page.nextCursor
        } while cursor != nil && remote.count < 1_000
        let records = try context.fetch(FetchDescriptor<ArtifactRecord>())
        for item in remote {
            if let record = records.first(where: { $0.remoteID == item.id }) {
                record.title = item.title
                if let visibility = item.visibility { record.visibility = visibility }
            } else {
                let record = ArtifactRecord(title: item.title, entryPath: item.entryPath ?? "", filePaths: [])
                record.remoteID = item.id
                record.remoteVersion = item.version
                record.visibility = item.visibility
                context.insert(record)
            }
        }
        let live = Set(remote.map(\.id))
        for record in records where record.message == nil {
            guard let id = record.remoteID, !live.contains(id) else { continue }
            files.delete(record.localID)
            context.delete(record)
        }
        try context.save()
    }

    /// The viewer for `https://anyrouter.dev/a/<id>`: a copy on the phone, else the user's own artifact read with its files
    /// (`GET /artifacts/{id}` and `/files/{path}`), else someone else's entry (`/download`), else Safari.
    func open(_ id: String) async -> Opened {
        let existing = try? context.fetch(FetchDescriptor<ArtifactRecord>(predicate: #Predicate { $0.remoteID == id })).first
        if let existing, files.data(of: existing.entryPath, in: existing.localID) != nil { return .record(existing) }
        if let remote = try? await service.artifact(id: id), let entry = remote.entryPath {
            let record = existing ?? ArtifactRecord(title: remote.title, entryPath: entry, filePaths: [])
            if existing == nil {
                record.remoteID = id
                context.insert(record)
            }
            var paths: [String] = []
            for path in remote.files where ArtifactPaths.problem(with: path) == nil {
                guard let data = try? await service.file(id: id, path: path), (try? files.write(data, to: path, in: record.localID)) != nil else { continue }
                paths.append(path)
            }
            record.title = remote.title
            record.entryPath = entry
            record.filePaths = paths
            record.remoteVersion = remote.version
            record.visibility = remote.visibility
            try? context.save()
            return .record(record)
        }
        if let data = try? await service.download(id: id), let entry = ArtifactLinkLogic.entryName(sniffing: data) {
            let record = ArtifactRecord(title: "Shared artifact", entryPath: entry, filePaths: [entry])
            record.remoteID = id
            guard (try? linkFiles.write(data, to: entry, in: record.localID)) != nil else { return .browser }
            return .shared(record)
        }
        return .browser
    }
}
