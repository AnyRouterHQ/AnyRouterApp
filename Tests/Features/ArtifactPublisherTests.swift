import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// A scripted AnyRouter Artifacts: records each call, answers from its fields.
private final class FakeArtifacts: ArtifactsService, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    private var sentFiles: [String: Data?] = [:]
    var remoteFiles: [String] = []
    var versionError: ArtifactsError?

    var calls: [String] { lock.withLock { log } }
    var lastFiles: [String: Data?] { lock.withLock { sentFiles } }
    private func note(_ call: String) { lock.withLock { log.append(call) } }

    func publish(title: String, entryPath: String, files: [String: Data]) async throws -> PublishedArtifact {
        note("publish \(title) \(entryPath) \(files.keys.sorted())")
        lock.withLock { sentFiles = files.mapValues { $0 } }
        return PublishedArtifact(id: "k3Vx9TqLm2Ab7Zcd", version: 1, visibility: .private)
    }

    func publishVersion(id: String, base: Int, files: [String: Data?]) async throws -> PublishedArtifact {
        note("version \(id) on \(base)")
        lock.withLock { sentFiles = files }
        if let versionError { throw versionError }
        return PublishedArtifact(id: id, version: base + 1, visibility: .unlisted)
    }

    func setVisibility(id: String, _ visibility: ArtifactVisibility) async throws { note("visibility \(id) \(visibility.rawValue)") }
    func list(cursor: String?, limit: Int) async throws -> ArtifactPage { ArtifactPage(items: [], nextCursor: nil) }
    func artifact(id: String) async throws -> RemoteArtifact {
        note("read \(id)")
        return RemoteArtifact(id: id, title: "Chart", files: remoteFiles)
    }
    func file(id: String, path: String) async throws -> Data { Data() }
    func download(id: String) async throws -> Data { Data() }
    func delete(id: String) async throws {}
}

private final class CountingApprover: ToolApproving, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [ToolApprovalRequest] = []
    var requests: [ToolApprovalRequest] { lock.withLock { seen } }
    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        lock.withLock { seen.append(request) }
        return .allowOnce
    }
}

/// `publish_artifact` and the viewer's Publish and Visibility (the guide's Publishing and Versions rules). Publishing asks
/// every time and is always private; only the viewer's menu changes who can open an artifact.
@MainActor
struct ArtifactPublisherTests {
    private let context: ModelContext
    private let files = ArtifactFiles(root: makeTempDirectory().appending(path: "Artifacts"))
    private let service = FakeArtifacts()

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private func json(_ text: String) -> JSONValue { JSONValue.parse(text) ?? .null }

    private func made() throws -> (ArtifactStore, ArtifactRecord) {
        let store = ArtifactStore(context: context, files: files)
        _ = try store.create(json(#"{"title":"Chart","entry_path":"index.html","files":{"index.html":"<h1>v1</h1>","app.js":"1"}}"#))
        return (store, try #require(try context.fetch(FetchDescriptor<ArtifactRecord>()).first))
    }

    private var publisher: ArtifactPublisher { ArtifactPublisher(context: context, service: service, files: files) }

    @Test func theFirstPublishSendsTheLocalFilesAndKeepsTheLinkPrivate() async throws {
        let (_, record) = try made()
        let published = try await publisher.publish(record)
        #expect(service.calls == ["publish Chart index.html [\"app.js\", \"index.html\"]"])
        #expect(published.visibility == .private)
        #expect(record.remoteID == "k3Vx9TqLm2Ab7Zcd" && record.remoteVersion == 1 && record.visibility == .private)
        #expect(record.url?.absoluteString == "https://anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd")
    }

    @Test func aLaterPublishShipsAVersionOnTheLastOneAndRemovesFilesNoLongerLocal() async throws {
        let (store, record) = try made()
        try await publisher.publish(record)
        _ = try store.update(json(#"{"artifact_id":"\#(record.localID.uuidString)","files":{"app.js":null,"index.html":"<h1>v2</h1>"}}"#))
        service.remoteFiles = ["index.html", "app.js"]
        let next = try await publisher.publish(record)
        #expect(service.calls.suffix(2) == ["read k3Vx9TqLm2Ab7Zcd", "version k3Vx9TqLm2Ab7Zcd on 1"])
        #expect(service.lastFiles == ["index.html": Data("<h1>v2</h1>".utf8), "app.js": nil])
        #expect(next.version == 2 && record.remoteVersion == 2 && record.visibility == .unlisted)
    }

    @Test func onlyThePublishedCanChangeVisibility() async throws {
        let (_, record) = try made()
        try await publisher.setVisibility(record, .public)
        #expect(service.calls.isEmpty, "a local artifact has no link to change")
        try await publisher.publish(record)
        try await publisher.setVisibility(record, .unlisted)
        #expect(service.calls.last == "visibility k3Vx9TqLm2Ab7Zcd unlisted" && record.visibility == .unlisted)
    }

    @Test func theToolAsksEveryTimeAndAConflictIsShownToTheModel() async throws {
        let (store, record) = try made()
        let tools = store.tools(publishing: service)
        #expect(tools.map(\.name) == ["create_artifact", "update_artifact", "publish_artifact"])
        #expect(ArtifactStore(context: context, files: files).tools(publishing: nil).map(\.name) == ["create_artifact", "update_artifact"])
        let publish = try #require(tools.last)
        #expect(publish.sideEffect == .external && !publish.undoesInsteadOfAsking && publish.sourceID == ToolSourceCatalog.anyRouter.id)
        #expect(!publish.schema.properties.map(\.name).contains("visibility"), "who can open it is never a tool option")

        let approver = CountingApprover()
        let host = AgentToolHost(builtIns: tools, search: nil, mcp: nil, approver: approver)
        let call = ToolCall(id: "p1", name: "publish_artifact", argumentsJSON: #"{"artifact_id":"\#(record.localID.uuidString)"}"#)
        let first = await host.execute(call)
        #expect(!first.isError && first.text.hasPrefix("Published privately at https://anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd, version 1."))
        service.versionError = .versionConflict(current: 3)
        let second = await host.execute(call)
        #expect(second.isError && second.text.contains("A newer version (3)"))
        #expect(approver.requests.count == 2, "asked for each publish, never always allowed")
        #expect(approver.requests.allSatisfy { $0.serverName == "AnyRouter" && $0.reason?.contains("private") == true })
        let unknown = await host.execute(ToolCall(id: "p2", name: "publish_artifact", argumentsJSON: #"{"artifact_id":"\#(UUID().uuidString)"}"#))
        #expect(unknown.isError && unknown.text.hasPrefix("No artifact has the id"))
    }

    @Test func thePublishedReplyNamesTheLinkAndVersion() {
        let text = ArtifactToolLogic.publishedReply(PublishedArtifact(id: "abc", version: 4, visibility: .private))
        #expect(text.hasPrefix("Published privately at https://anyrouter.dev/a/abc, version 4."))
        #expect(ArtifactViewerLogic.label(for: .private) == "Private" && ArtifactViewerLogic.label(for: .unlisted) == "Unlisted"
                && ArtifactViewerLogic.label(for: .public) == "Public")
    }
}
