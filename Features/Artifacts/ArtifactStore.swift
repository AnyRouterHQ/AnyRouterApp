import Foundation
import SwiftData

/// Makes and changes local artifacts for `create_artifact` and `update_artifact`. The files go to `ArtifactFiles` and
/// nothing leaves the device.
@MainActor
final class ArtifactStore {
    private let context: ModelContext
    /// The reply whose calls made the artifact; nil outside a chat.
    private let reply: MessageRecord?
    private let files: ArtifactFiles
    private let now: () -> Date

    init(context: ModelContext, reply: MessageRecord? = nil, files: ArtifactFiles = .shared, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.reply = reply
        self.files = files
        self.now = now
    }

    /// The tools a chat offers: create and update, then publish when AnyRouter Artifacts is there.
    func tools(publishing service: (any ArtifactsService)?) -> [any BuiltInTool] {
        let local: [any BuiltInTool] = [CreateArtifactTool(store: self), UpdateArtifactTool(store: self)]
        guard let service else { return local }
        return local + [PublishArtifactTool(publisher: ArtifactPublisher(context: context, service: service, files: files))]
    }

    func create(_ arguments: JSONValue) throws -> String {
        let draft = try ArtifactToolLogic.draft(from: arguments)
        let record = ArtifactRecord(title: draft.title, entryPath: draft.entryPath, filePaths: draft.files.keys.sorted(), createdAt: now())
        do {
            for (path, text) in draft.files { try files.write(text, to: path, in: record.localID) }
        } catch {
            files.delete(record.localID)
            throw BuiltInToolError("The files could not be saved: \(error.localizedDescription)")
        }
        context.insert(record)
        record.message = reply
        try context.save()
        return ArtifactToolLogic.reply(id: record.localID, title: record.title, kind: record.kind, files: record.filePaths.count, revision: 1)
    }

    func update(_ arguments: JSONValue) throws -> String {
        let change = try ArtifactToolLogic.change(from: arguments)
        guard let record = try record(change.id) else { throw BuiltInToolError("No artifact has the id \(change.id.uuidString).") }
        let paths = ArtifactToolLogic.paths(record.filePaths, applying: change.files)
        let entry = change.entryPath ?? record.entryPath
        if let problem = ArtifactPaths.problem(paths: paths, entry: entry) { throw BuiltInToolError(problem) }
        for (path, text) in change.files {
            if let text { try files.write(text, to: path, in: record.localID) } else { files.remove(path, in: record.localID) }
        }
        record.filePaths = paths
        record.entryPath = entry
        if let title = change.title { record.title = title }
        record.revision += 1
        record.updatedAt = now()
        try context.save()
        return ArtifactToolLogic.reply(
            id: record.localID, title: record.title, kind: record.kind, files: paths.count, revision: record.revision)
    }

    func record(_ id: UUID) throws -> ArtifactRecord? {
        try context.fetch(FetchDescriptor<ArtifactRecord>(predicate: #Predicate { $0.localID == id })).first
    }
}
