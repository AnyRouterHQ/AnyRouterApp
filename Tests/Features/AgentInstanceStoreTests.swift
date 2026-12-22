import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private func readBody(_ request: URLRequest) -> Data {
    let stream = request.httpBodyStream
    var data = request.httpBody ?? Data()
    if let stream {
        stream.open()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        stream.close()
    }
    return data
}

@MainActor
struct AgentInstanceStoreTests {
    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String] = []
        private var storedBody: [String: String]?

        func add(_ entry: String) { lock.withLock { entries.append(entry) } }
        var all: [String] { lock.withLock { entries } }
        func setBody(_ value: [String: String]?) { lock.withLock { storedBody = value } }
        var body: [String: String]? { lock.withLock { storedBody } }
    }

    private func client(_ api: StubbedAPI) -> AgentInstancesClient {
        AgentInstancesClient(config: api.config, session: api.session, sessionToken: { "eyJ.session" })
    }

    private func makeContext() throws -> ModelContext {
        ModelContext(try ModelContainer.anyRouter(inMemory: true))
    }

    @Test func pullUpsertsRemoteInstancesAndClearsDirty() async throws {
        let remote = ##"""
        {"items":[
          {"id":"r1","name":"Remote","config":{"k":"v"},"memory":[{"m":1}],"updatedAt":200},
          {"id":"r2","name":"Remote 2","updatedAt":300}
        ],"nextCursor":null}
        """##
        let api = StubbedAPI { request in
            guard request.url?.path == "/api/v1/agent/instances", request.httpMethod == "GET" else {
                return StubRegistry.Reply(status: 400)
            }
            return StubRegistry.Reply(body: Data(remote.utf8))
        }
        let context = try makeContext()
        let store = AgentInstanceStore(client: client(api), tokens: FakeTokens("sk-ar-test"), context: context)
        await store.pull()
        #expect(store.lastError == nil)
        #expect(store.instances.map(\.id).sorted() == ["r1", "r2"])
        let records = try context.fetch(FetchDescriptor<AgentInstanceRecord>())
        #expect(records.count == 2)
        #expect(records.first { $0.id == "r1" }?.config == ["k": .string("v")])
        #expect(records.first { $0.id == "r1" }?.memory == .array([.object(["m": .number(1)])]))
        #expect(records.allSatisfy { !$0.isDirty })
    }

    @Test func pullKeepsANewerDirtyLocalRecordAndPushesThePatch() async throws {
        let seen = Seen()
        let api = StubbedAPI { request in
            if request.httpMethod == "GET" {
                return StubRegistry.Reply(
                    body: Data(##"{"items":[{"id":"a1","name":"Remote","updatedAt":100}],"nextCursor":null}"##.utf8))
            }
            seen.add("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            return StubRegistry.Reply(
                body: Data(##"{"id":"a1","name":"Local edit","updatedAt":500}"##.utf8))
        }
        let context = try makeContext()
        context.insert(AgentInstanceRecord(
            id: "a1", name: "Local edit",
            createdAt: AgentInstanceClock.date(fromMillis: 100),
            updatedAt: AgentInstanceClock.date(fromMillis: 400),
            isDirty: true))
        try context.save()

        let store = AgentInstanceStore(client: client(api), tokens: FakeTokens("sk-ar-test"), context: context)
        await store.pull()

        #expect(seen.all == ["PATCH /api/v1/agent/instances/a1"])
        #expect(store.instances.first?.name == "Local edit")
        let fetched = try context.fetch(FetchDescriptor<AgentInstanceRecord>())
        let record = try #require(fetched.first { $0.id == "a1" })
        #expect(!record.isDirty)
        #expect(record.updatedAt == AgentInstanceClock.date(fromMillis: 500))
    }

    @Test func pushPendingCreatesADirtyRecordAndDeletesATombstone() async throws {
        let seen = Seen()
        let api = StubbedAPI { request in
            seen.add("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            if request.httpMethod == "DELETE" { return StubRegistry.Reply(status: 204, body: Data()) }
            return StubRegistry.Reply(
                body: Data(##"{"id":"c1","name":"New","updatedAt":50}"##.utf8))
        }
        let context = try makeContext()
        context.insert(AgentInstanceRecord(
            id: "c1", name: "New", updatedAt: AgentInstanceClock.date(fromMillis: 40), isDirty: true))
        context.insert(AgentInstanceRecord(id: "d1", name: "Gone", isDirty: true, deletedAt: Date()))
        try context.save()

        let store = AgentInstanceStore(client: client(api), tokens: FakeTokens("sk-ar-test"), context: context)
        await store.pushPending()

        #expect(Set(seen.all) == [
            "POST /api/v1/agent/instances", "DELETE /api/v1/agent/instances/d1",
        ])
        #expect(store.instances.map(\.id) == ["c1"])
        let remaining = try context.fetch(FetchDescriptor<AgentInstanceRecord>())
        #expect(remaining.map(\.id) == ["c1"])
        #expect(remaining.first?.isDirty == false)
    }

    @Test func pullDeletesCleanLocalRecordsMissingFromTheFullRemoteSet() async throws {
        let api = StubbedAPI { request in
            guard request.httpMethod == "GET" else { return StubRegistry.Reply(status: 400) }
            return StubRegistry.Reply(body: Data(##"{"items":[],"nextCursor":null}"##.utf8))
        }
        let context = try makeContext()
        context.insert(AgentInstanceRecord(id: "gone", name: "Gone", isDirty: false))
        try context.save()

        let store = AgentInstanceStore(client: client(api), tokens: FakeTokens("sk-ar-test"), context: context)
        await store.pull()

        #expect(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).isEmpty)
        #expect(store.instances.isEmpty)
    }

    @Test func putAuthSendsTheSecretAndUpdatesTheLocalNonSecretHint() async throws {
        let seen = Seen()
        let api = StubbedAPI { request in
            seen.add("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            let data = readBody(request)
            seen.setBody((try? JSONSerialization.jsonObject(with: data)) as? [String: String])
            return StubRegistry.Reply(
                status: 200, body: Data(##"{"ok":true,"authConfigured":true,"authHint":"hint"}"##.utf8))
        }
        let context = try makeContext()
        context.insert(AgentInstanceRecord(id: "a1", name: "Bot"))
        try context.save()

        let store = AgentInstanceStore(client: client(api), tokens: FakeTokens("sk-ar-test"), context: context)
        await store.putAuth(id: "a1", secret: "sk-secret", hint: "hint")

        #expect(seen.all == ["PUT /api/v1/agent/instances/a1/auth"])
        #expect(seen.body == ["secret": "sk-secret", "hint": "hint"])
        #expect(store.lastError == nil)
        #expect(store.instances.first?.authConfigured == true && store.instances.first?.authHint == "hint")
        let fetched = try context.fetch(FetchDescriptor<AgentInstanceRecord>())
        let record = try #require(fetched.first { $0.id == "a1" })
        #expect(record.authConfigured == true && record.authHint == "hint")
    }

    @Test func signedOutAndSessionErrorsAreReportedWithoutARequest() async throws {
        let api = StubbedAPI { _ in
            Issue.record("no request")
            return StubRegistry.Reply(status: 500)
        }
        let context = try makeContext()
        let signedOut = AgentInstanceStore(client: client(api), tokens: FakeTokens(nil), context: context)
        await signedOut.pull()
        #expect(signedOut.lastError == AnyRouterError.signedOut.errorDescription)

        let noSessionClient = AgentInstancesClient(
            config: api.config, session: api.session,
            sessionToken: { throw ClerkSignInFailure.message("ended") })
        let noSession = AgentInstanceStore(
            client: noSessionClient, tokens: FakeTokens("sk-ar-test"), context: context)
        await noSession.pull()
        #expect(noSession.lastError == AgentInstancesClient.sessionNeededText)

        // A dirty record makes pushPending actually reach the client and hit the same session error.
        context.insert(AgentInstanceRecord(id: "dirty", name: "Dirty", isDirty: true))
        try context.save()
        await noSession.pushPending()
        #expect(noSession.lastError == AgentInstancesClient.sessionNeededText)
    }

    @Test func aPullErrorIsReportedAndLeavesRecordsAlone() async throws {
        let api = StubbedAPI { _ in
            StubRegistry.Reply(status: 500, body: Data(##"{"error":{"message":"Boom"}}"##.utf8))
        }
        let context = try makeContext()
        let store = AgentInstanceStore(client: client(api), tokens: FakeTokens("sk-ar-test"), context: context)
        await store.pull()
        #expect(store.lastError == "Boom")
        #expect(store.instances.isEmpty)
    }
}
