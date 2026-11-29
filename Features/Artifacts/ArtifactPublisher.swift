import Foundation
import SwiftData

/// Puts a local artifact on AnyRouter and changes who can open it. The first publish makes a private artifact; later ones
/// ship a new version on the one published last, so a version someone else published in between is a conflict to show.
@MainActor
final class ArtifactPublisher {
    private let context: ModelContext
    private let service: any ArtifactsService
    private let files: ArtifactFiles

    init(context: ModelContext, service: any ArtifactsService, files: ArtifactFiles = .shared) {
        self.context = context
        self.service = service
        self.files = files
    }

    /// `publish_artifact`.
    func publish(arguments: JSONValue) async throws -> String {
        let id = try ArtifactToolLogic.artifactID(from: arguments)
        guard let record = try ArtifactStore(context: context, files: files).record(id) else {
            throw BuiltInToolError("No artifact has the id \(id.uuidString).")
        }
        return ArtifactToolLogic.publishedReply(try await publish(record))
    }

    /// The local files as they are now. A new version also removes the published paths that are no longer local.
    @discardableResult
    func publish(_ record: ArtifactRecord) async throws -> PublishedArtifact {
        var local: [String: Data] = [:]
        for path in record.filePaths {
            if let data = files.data(of: path, in: record.localID) { local[path] = data }
        }
        let published: PublishedArtifact
        if let id = record.remoteID, let base = record.remoteVersion {
            var changes: [String: Data?] = local.mapValues { $0 }
            for path in try await service.artifact(id: id).files where local[path] == nil { changes.updateValue(nil, forKey: path) }
            published = try await service.publishVersion(id: id, base: base, files: changes)
        } else {
            published = try await service.publish(title: record.title, entryPath: record.entryPath, files: local)
        }
        record.remoteID = published.id
        record.remoteVersion = published.version
        record.visibility = published.visibility
        try context.save()
        return published
    }

    /// The viewer's Visibility menu: the only place an artifact becomes unlisted or public.
    func setVisibility(_ record: ArtifactRecord, _ visibility: ArtifactVisibility) async throws {
        guard let id = record.remoteID else { return }
        try await service.setVisibility(id: id, visibility)
        record.visibility = visibility
        try context.save()
    }
}
