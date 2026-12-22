import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// `create_artifact` and `update_artifact` save what a publish would accept (the public artifacts guide), and they never
/// ask: a local artifact is app content that stays on the device.
struct ArtifactToolLogicTests {
    private func json(_ text: String) -> JSONValue { JSONValue.parse(text) ?? .null }

    @Test func aDraftReadsTitleEntryAndFiles() throws {
        let draft = try ArtifactToolLogic.draft(from: json(#"{"title":"  Chart  ","entry_path":"index.html","files":{"index.html":"<h1>Hi</h1>","app.js":"1"}}"#))
        #expect(draft == ArtifactToolLogic.Draft(title: "Chart", entryPath: "index.html", files: ["index.html": "<h1>Hi</h1>", "app.js": "1"]))
    }

    @Test func aDraftThatAPublishWouldRefuseIsRefusedHere() {
        let bad = [
            #"{"entry_path":"index.html","files":{"index.html":"x"}}"#,
            #"{"title":"   ","entry_path":"index.html","files":{"index.html":"x"}}"#,
            #"{"title":"T","files":{"index.html":"x"}}"#,
            #"{"title":"T","entry_path":"index.html","files":{}}"#,
            #"{"title":"T","entry_path":"index.html","files":{"index.html":3}}"#,
            #"{"title":"T","entry_path":"app.js","files":{"app.js":"x"}}"#,
            #"{"title":"T","entry_path":"index.html","files":{"index.html":"x","../y.css":"y"}}"#,
        ]
        for text in bad { #expect(throws: BuiltInToolError.self, "\(text)") { try ArtifactToolLogic.draft(from: json(text)) } }
    }

    @Test func aLongTitleIsCutTo120Characters() throws {
        #expect(try ArtifactToolLogic.cleanTitle(String(repeating: "a", count: 200)).count == 120)
        #expect(throws: BuiltInToolError.self) { try ArtifactToolLogic.cleanTitle(nil) }
    }

    @Test func aChangeReadsNewTextRemovalsTitleAndEntry() throws {
        let id = UUID()
        let change = try ArtifactToolLogic.change(from: json(#"{"artifact_id":" \#(id.uuidString) ","files":{"a.md":"new","b.md":null},"title":"T2","entry_path":"a.md"}"#))
        #expect(change == ArtifactToolLogic.Change(id: id, title: "T2", entryPath: "a.md", files: ["a.md": "new", "b.md": nil]))
    }

    @Test func aChangeNeedsAnIdTextOrNullAndSomethingToChange() {
        let id = UUID().uuidString
        let bad = [
            #"{"files":{"a.md":"x"}}"#,
            #"{"artifact_id":"nope","files":{"a.md":"x"}}"#,
            #"{"artifact_id":"\#(id)","files":{"a.md":1}}"#,
            #"{"artifact_id":"\#(id)"}"#,
            #"{"artifact_id":"\#(id)","title":" "}"#,
        ]
        for text in bad { #expect(throws: BuiltInToolError.self, "\(text)") { try ArtifactToolLogic.change(from: json(text)) } }
    }

    @Test func anUpdateAddsReplacesAndRemovesPathsAndKeepsTheRest() {
        let paths = ArtifactToolLogic.paths(["index.html", "app.js", "old.css"], applying: ["old.css": nil, "new.css": "x", "app.js": "y"])
        #expect(paths == ["app.js", "index.html", "new.css"])
    }

    @Test func theReplyStartsWithTheIdUpdateTakes() {
        let id = UUID()
        let made = ArtifactToolLogic.reply(id: id, title: "Chart", kind: .page, files: 1, revision: 1)
        #expect(made.hasPrefix("Artifact \(id.uuidString) made: “Chart”, page, 1 file."))
        let updated = ArtifactToolLogic.reply(id: id, title: "Chart", kind: .page, files: 2, revision: 3)
        #expect(updated.contains("updated to revision 3") && updated.contains("2 files"))
    }

    /// The card under a reply finds its artifact by this id, for a create and for an update alike.
    @Test func theIDReadsBackFromAReplyAndFromNothingElse() {
        let id = UUID()
        #expect(ArtifactToolLogic.artifactID(inReply: ArtifactToolLogic.reply(id: id, title: "Chart", kind: .page, files: 1, revision: 1)) == id)
        #expect(ArtifactToolLogic.artifactID(inReply: ArtifactToolLogic.reply(id: id, title: "Chart", kind: .page, files: 1, revision: 2)) == id)
        #expect(ArtifactToolLogic.artifactID(inReply: "No artifact has the id \(id.uuidString).") == nil)
        #expect(ArtifactToolLogic.artifactID(inReply: "Artifact made") == nil)
    }
}

@MainActor
struct ArtifactStoreTests {
    private let context: ModelContext
    private let files = ArtifactFiles(root: makeTempDirectory().appending(path: "Artifacts"))
    private let date = Date(timeIntervalSince1970: 500)

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private func json(_ text: String) -> JSONValue { JSONValue.parse(text) ?? .null }

    private func store(_ reply: MessageRecord? = nil, files: ArtifactFiles? = nil) -> ArtifactStore {
        ArtifactStore(context: context, reply: reply, files: files ?? self.files, now: { self.date })
    }

    private func made(_ store: ArtifactStore) throws -> ArtifactRecord {
        _ = try store.create(json(#"{"title":"Chart","entry_path":"index.html","files":{"index.html":"<h1>v1</h1>","app.js":"1","old.css":"a{}"}}"#))
        return try #require(try context.fetch(FetchDescriptor<ArtifactRecord>()).first)
    }

    @Test func createSavesTheFilesAndARecordOnTheReply() throws {
        let reply = MessageRecord(role: .assistant, content: "")
        context.insert(reply)
        let record = try made(store(reply))
        #expect(record.title == "Chart" && record.entryPath == "index.html" && record.kind == .page)
        #expect(record.filePaths == ["app.js", "index.html", "old.css"] && record.revision == 1 && record.createdAt == date)
        #expect(record.message === reply && reply.artifacts.count == 1)
        #expect(files.data(of: "index.html", in: record.localID) == Data("<h1>v1</h1>".utf8))
        #expect(try store().record(record.localID) === record)
    }

    @Test func deleteRemovesTheRecordAndEveryFile() throws {
        let store = store()
        let record = try made(store)
        let id = record.localID
        try store.delete(record)
        #expect(try store.record(id) == nil)
        #expect(files.data(of: "index.html", in: id) == nil && files.data(of: "app.js", in: id) == nil)
    }

    @Test func aStoreWithoutAClockStampsTheCurrentDate() throws {
        let before = Date()
        let store = ArtifactStore(context: context, files: files)
        let record = try made(store)
        let after = Date()
        #expect(record.createdAt >= before && record.createdAt <= after)
    }

    @Test func aCreateWhoseFilesCannotBeSavedLeavesNothing() throws {
        let blocked = makeTempDirectory().appending(path: "file")
        try Data("not a folder".utf8).write(to: blocked)
        let store = store(files: ArtifactFiles(root: blocked))
        #expect(throws: BuiltInToolError.self) {
            try store.create(json(#"{"title":"T","entry_path":"index.html","files":{"index.html":"x"}}"#))
        }
        #expect(try context.fetch(FetchDescriptor<ArtifactRecord>()).isEmpty)
    }

    @Test func updateReplacesRemovesAndKeepsFilesAndCountsTheRevision() throws {
        let store = store()
        let record = try made(store)
        let id = record.localID.uuidString
        let text = try store.update(json(#"{"artifact_id":"\#(id)","title":"Chart 2","files":{"index.html":"<h1>v2</h1>","old.css":null}}"#))
        #expect(text.contains("updated to revision 2"))
        #expect(record.title == "Chart 2" && record.revision == 2 && record.filePaths == ["app.js", "index.html"])
        #expect(files.data(of: "index.html", in: record.localID) == Data("<h1>v2</h1>".utf8))
        #expect(files.data(of: "old.css", in: record.localID) == nil)
        #expect(files.data(of: "app.js", in: record.localID) == Data("1".utf8))
        _ = try store.update(json(##"{"artifact_id":"\##(id)","entry_path":"README.md","files":{"README.md":"# Hi"}}"##))
        #expect(record.entryPath == "README.md" && record.kind == .markdown && record.revision == 3 && record.title == "Chart 2")
    }

    @Test func anUpdateThatBreaksTheFileSetOrNamesNoArtifactIsRefused() throws {
        let store = store()
        let record = try made(store)
        let id = record.localID.uuidString
        #expect(throws: BuiltInToolError.self) { try store.update(json(#"{"artifact_id":"\#(id)","files":{"index.html":null}}"#)) }
        #expect(throws: BuiltInToolError.self) { try store.update(json(#"{"artifact_id":"\#(UUID().uuidString)","title":"x"}"#)) }
        #expect(record.revision == 1 && record.filePaths.contains("index.html"))
    }

    @Test func anUpdateWhoseFileCannotBeWrittenThrows() throws {
        let record = try made(store())
        let blocked = makeTempDirectory().appending(path: "file")
        try Data("not a folder".utf8).write(to: blocked)
        let stuck = store(files: ArtifactFiles(root: blocked))
        #expect(throws: (any Error).self) {
            try stuck.update(json(#"{"artifact_id":"\#(record.localID.uuidString)","files":{"index.html":"v2"}}"#))
        }
    }

    /// A page saved from Paper: one Markdown file, listed like any artifact and tied to no chat.
    @Test func aSavedPageIsAMarkdownArtifactOnThisDevice() throws {
        let page = "# Gaussian integral\n\n$$x^2$$"
        let record = try store().save(title: "Gaussian integral", entryPath: PaperLogic.artifactPath, text: page)
        #expect(record.title == "Gaussian integral" && record.entryPath == "paper.md" && record.kind == .markdown)
        #expect(record.filePaths == ["paper.md"] && record.message == nil && record.createdAt == date)
        #expect(files.data(of: "paper.md", in: record.localID) == Data(page.utf8))
        #expect(try context.fetch(FetchDescriptor<ArtifactRecord>()).count == 1)
        #expect(throws: BuiltInToolError.self) { try store().save(title: "T", entryPath: "../paper.md", text: page) }
        #expect(throws: BuiltInToolError.self) { try store().save(title: "T", entryPath: "notes.txt", text: page) }
        #expect(try context.fetch(FetchDescriptor<ArtifactRecord>()).count == 1, "a refused save leaves nothing")
    }

    /// A publish is the one moment a device artifact gets an AnyRouter id: the record must hold exactly what came back.
    @Test func publishSendsEveryFileAndKeepsTheIDVersionAndVisibility() async throws {
        let store = store()
        let record = try made(store)
        let sent = SentUploads()
        try await store.publish(record) { upload in
            sent.add(upload)
            return PublishedArtifact(id: "pub01", version: 1, visibility: .private)
        }
        #expect(sent.all == [ArtifactUpload(
            title: "Chart", entryPath: "index.html", files: ["index.html": "<h1>v1</h1>", "app.js": "1", "old.css": "a{}"])])
        #expect(record.remoteID == "pub01" && record.remoteVersion == 1 && record.visibility == .private)
        #expect(record.url?.absoluteString == "https://anyrouter.dev/a/pub01")
        #expect(!context.hasChanges, "the id is saved, not only set")
    }

    @Test func aPublishThatFailsLeavesTheArtifactUnpublished() async throws {
        let store = store()
        let record = try made(store)
        await #expect(throws: AnyRouterError.signedOut) {
            try await store.publish(record) { _ in throw AnyRouterError.signedOut }
        }
        #expect(record.remoteID == nil && record.remoteVersion == nil && record.visibility == nil)
    }

    /// A second page for the same artifact, or a page with a file missing, is worse than a refusal.
    @Test func aPublishedArtifactOrOneWithAMissingFileSendsNothing() async throws {
        let store = store()
        let record = try made(store)
        files.remove("app.js", in: record.localID)
        let sent = SentUploads()
        await #expect(throws: BuiltInToolError("The file app.js is no longer on this device.")) {
            try await store.publish(record) { sent.add($0); return PublishedArtifact(id: "x", version: 1, visibility: .private) }
        }
        record.remoteID = "pub01"
        await #expect(throws: BuiltInToolError("This artifact is already on AnyRouter.")) {
            try await store.publish(record) { sent.add($0); return PublishedArtifact(id: "x", version: 1, visibility: .private) }
        }
        #expect(sent.all.isEmpty && record.remoteID == "pub01")
    }

    @Test func theToolsRunWithoutAskingThroughTheChatsToolHost() async throws {
        let store = store()
        let tools = store.tools
        #expect(tools.map(\.name) == ["create_artifact", "update_artifact"])
        #expect(tools.allSatisfy { $0.sideEffect == .write && $0.undoesInsteadOfAsking })
        let approver = ArtifactCountingApprover()
        let host = AgentToolHost(builtIns: tools, search: nil, mcp: nil, approver: approver)
        let create = #"{"title":"Chart","entry_path":"index.html","files":{"index.html":"x"}}"#
        let made = await host.execute(ToolCall(id: "c1", name: "create_artifact", argumentsJSON: create))
        #expect(!made.isError && made.text.hasPrefix("Artifact "))
        let record = try #require(try context.fetch(FetchDescriptor<ArtifactRecord>()).first)
        let update = #"{"artifact_id":"\#(record.localID.uuidString)","title":"Chart 2"}"#
        let changed = await host.execute(ToolCall(id: "c2", name: "update_artifact", argumentsJSON: update))
        #expect(!changed.isError && record.title == "Chart 2")
        #expect(approver.asked == 0)
    }
}

private final class SentUploads: @unchecked Sendable {
    private let lock = NSLock()
    private var uploads: [ArtifactUpload] = []

    func add(_ upload: ArtifactUpload) { lock.withLock { uploads.append(upload) } }
    var all: [ArtifactUpload] { lock.withLock { uploads } }
}

private final class ArtifactCountingApprover: ToolApproving, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var asked: Int { lock.withLock { count } }
    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        lock.withLock { count += 1 }
        return .deny
    }
}
