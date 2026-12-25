import Foundation
import SwiftData

@MainActor
final class ArtifactStore {
    private let context: ModelContext
    private let reply: MessageRecord?
    private let files: ArtifactFiles
    private let now: () -> Date

    init(context: ModelContext, reply: MessageRecord? = nil, files: ArtifactFiles = .shared, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.reply = reply
        self.files = files
        self.now = now
    }

    var tools: [any BuiltInTool] { tools(asking: false) }

    /// With `asking` every call shows a card. With `ownOnly` only a change to an artifact that was made in another chat does.
    func tools(asking: Bool, ownOnly: Bool = false) -> [any BuiltInTool] {
        [
            CreateArtifactTool(store: self, undoesInsteadOfAsking: !asking),
            UpdateArtifactTool(store: self, undoesInsteadOfAsking: !asking, ownOnly: ownOnly),
        ]
    }

    /// Why a change asks, when only this chat's own artifacts change without a card. Nil for one of its own, and for a call
    /// that changes nothing because it names none.
    func otherChatNote(for arguments: JSONValue) throws -> String? {
        guard let change = try? ArtifactToolLogic.change(from: arguments), let record = try record(change.id) else { return nil }
        if let chat = reply?.thread?.id, record.message?.thread?.id == chat { return nil }
        return "This changes an artifact that this task did not make."
    }

    func create(_ arguments: JSONValue) throws -> String {
        let draft = try ArtifactToolLogic.draft(from: arguments)
        let record = try insert(title: draft.title, entryPath: draft.entryPath, files: draft.files)
        return ArtifactToolLogic.reply(id: record.localID, title: record.title, kind: record.kind, files: record.filePaths.count, revision: 1)
    }

    /// One text file the person saved from a mini app (a Paper page), as an artifact on this device.
    @discardableResult
    func save(title: String, entryPath: String, text: String) throws -> ArtifactRecord {
        if let problem = ArtifactPaths.problem(paths: [entryPath], entry: entryPath) { throw BuiltInToolError(problem) }
        return try insert(title: title, entryPath: entryPath, files: [entryPath: text])
    }

    private func insert(title: String, entryPath: String, files drafts: [String: String]) throws -> ArtifactRecord {
        let record = ArtifactRecord(title: title, entryPath: entryPath, filePaths: drafts.keys.sorted(), createdAt: now())
        do {
            for (path, text) in drafts { try files.write(text, to: path, in: record.localID) }
        } catch {
            files.delete(record.localID)
            throw BuiltInToolError("The files could not be saved: \(error.localizedDescription)")
        }
        context.insert(record)
        record.message = reply
        try context.save()
        return record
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

    /// Removes the artifact and its files from this device. A page on AnyRouter stays.
    func delete(_ record: ArtifactRecord) throws {
        let id = record.localID
        context.delete(record)
        try context.save()
        files.delete(id)
    }

    /// Sends the artifact's files through `send` and keeps the AnyRouter id, version and visibility it answers with. The
    /// view asks the user before every call. Nothing on the record changes when the send fails.
    func publish(_ record: ArtifactRecord, send: @Sendable (ArtifactUpload) async throws -> PublishedArtifact) async throws {
        guard record.remoteID == nil else { throw BuiltInToolError("This artifact is already on AnyRouter.") }
        var texts: [String: String] = [:]
        for path in record.filePaths {
            guard let data = files.data(of: path, in: record.localID) else {
                throw BuiltInToolError("The file \(path) is no longer on this device.")
            }
            texts[path] = String(decoding: data, as: UTF8.self)
        }
        let published = try await send(ArtifactUpload(title: record.title, entryPath: record.entryPath, files: texts))
        record.remoteID = published.id
        record.remoteVersion = published.version
        record.visibility = published.visibility
        try context.save()
    }

    func record(_ id: UUID) throws -> ArtifactRecord? {
        try context.fetch(FetchDescriptor<ArtifactRecord>(predicate: #Predicate { $0.localID == id })).first
    }
}
