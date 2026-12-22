import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct AgentInstanceStoreTests {
    private let server = AgentServerDouble()
    private let context: ModelContext

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private func makeStore(tokens: FakeTokens = FakeTokens("sk-ar-test")) -> AgentInstanceStore {
        let api = server.makeAPI()
        return AgentInstanceStore(
            client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { "eyJ.session" }),
            tokens: tokens, context: context)
    }

    private func record(_ id: String) throws -> AgentInstanceRecord? {
        try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first { $0.id == id }
    }

    @Test func aSyncReadsTheWholeAgentAndASecondOneReadsOnlyTheList() async throws {
        server.put("a", config: ["goal": .string("Watch the news")])
        let store = makeStore()
        await store.sync()
        #expect(store.lastError == nil && store.instances.map(\.id) == ["a"])
        #expect(try record("a")?.config == ["goal": .string("Watch the news")])
        await store.sync()
        #expect(server.requests == ["GET", "GET a", "GET"])
    }

    /// The bug this layer had: the list has no `config`, a pull wrote the missing field over the agent's, and the next
    /// edit sent the blank to the server.
    @Test func aSyncAndThenAnEditKeepTheConfigOnBothSides() async throws {
        server.put("a", config: ["goal": .string("Watch the news")])
        let store = makeStore()
        await store.sync()
        await store.sync()
        let agent = try #require(try record("a"))
        agent.name = "Renamed"
        agent.updatedAt = Date()
        agent.isDirty = true
        await store.sync()
        #expect(server.name(of: "a") == "Renamed" && server.config(of: "a") == ["goal": .string("Watch the news")])
        #expect(!agent.isDirty && agent.config == ["goal": .string("Watch the news")])
    }

    @Test func editsOnTwoDevicesMerge() async throws {
        server.put("a", config: ["goal": .string("old"), "sync": .bool(true)])
        let store = makeStore()
        await store.sync()
        let agent = try #require(try record("a"))
        agent.config["goal"] = .string("new")
        agent.isDirty = true
        server.put("a", name: "Renamed elsewhere", config: ["goal": .string("old"), "sync": .bool(false)])
        await store.sync()
        #expect(server.name(of: "a") == "Renamed elsewhere")
        #expect(server.config(of: "a") == ["goal": .string("new"), "sync": .bool(false)])
        #expect(agent.name == "Renamed elsewhere" && !agent.isDirty)
    }

    @Test func anAgentWhoseNewerCopyCannotBeReadIsNotPushed() async throws {
        server.put("a", config: ["goal": .string("old")])
        server.put("b")
        let store = makeStore()
        await store.sync()
        for agent in try context.fetch(FetchDescriptor<AgentInstanceRecord>()) {
            agent.name = "Edited"
            agent.isDirty = true
        }
        server.put("a", config: ["goal": .string("theirs")])
        server.refuse("GET a", status: 500)
        await store.sync()
        #expect(store.lastError == "Refused 500")
        #expect(server.config(of: "a") == ["goal": .string("theirs")] && !server.requests.contains("PATCH a"))
        #expect(try record("a")?.isDirty == true)
        #expect(server.name(of: "b") == "Edited", "one refused agent does not hold the others back")
        server.refuse("GET a", status: nil)
        await store.sync()
        #expect(store.lastError == nil && server.name(of: "a") == "Edited")
        #expect(server.config(of: "a") == ["goal": .string("theirs")])
    }

    @Test func anAgentMissingFromTheListIsRemovedOnlyWhenTheServerSaysItIsGone() async throws {
        server.put("moved")
        server.put("gone")
        let store = makeStore()
        await store.sync()
        server.leaveOutOfTheList("moved")
        server.remove("gone")
        await store.sync()
        #expect(store.instances.map(\.id) == ["moved"] && store.lastError == nil)
    }

    @Test func aListThatNeverEndsRemovesNothing() async throws {
        server.put("a")
        let store = makeStore()
        await store.sync()
        server.remove("a")
        server.neverFinishTheList()
        await store.sync()
        #expect(store.instances.map(\.id) == ["a"])
        #expect(server.requests.suffix(AgentInstancesClient.maxPages).allSatisfy { $0 == "GET" })
    }

    @Test func aNewAgentIsCreatedAndADeletedOneGoesAway() async throws {
        server.put("old")
        let store = makeStore()
        await store.sync()
        context.insert(AgentInstanceRecord(id: "new", name: "New", isDirty: true))
        try record("old")?.deletedAt = Date()
        await store.sync()
        #expect(server.name(of: "new") == "New" && server.name(of: "old") == nil)
        #expect(store.instances.map(\.id) == ["new"])
        #expect(try record("new")?.isDirty == false)
        #expect(try record("old") == nil)
    }

    @Test func aRetriedCreateSendsTheEditsMadeSince() async throws {
        server.put("a", name: "First try")
        server.leaveOutOfTheList("a")
        context.insert(AgentInstanceRecord(id: "a", name: "Edited since", isDirty: true))
        await makeStore().sync()
        #expect(server.requests == ["GET", "POST", "PATCH a"])
        #expect(server.name(of: "a") == "Edited since")
        #expect(try record("a")?.isDirty == false)
    }

    @Test func anEditOutlivesADeleteOnAnotherDevice() async throws {
        server.put("a", config: ["goal": .string("g")])
        let store = makeStore()
        await store.sync()
        let agent = try #require(try record("a"))
        agent.name = "Still wanted"
        agent.isDirty = true
        server.remove("a")
        await store.sync()
        await store.sync()
        #expect(server.name(of: "a") == "Still wanted" && server.config(of: "a") == ["goal": .string("g")])
    }

    @Test func aChangeMadeAfterADeleteBringsTheAgentBack() async throws {
        server.put("a")
        let store = makeStore()
        await store.sync()
        try record("a")?.deletedAt = AgentInstanceClock.date(fromMillis: 2_500)
        server.put("a", name: "Changed later")
        await store.sync()
        #expect(store.instances.map(\.name) == ["Changed later"])
        // Deleted here after everything the server has, and already gone there: the 404 counts as done.
        try record("a")?.deletedAt = Date()
        server.refuse("DELETE a", status: 404)
        await store.sync()
        #expect(try record("a") == nil)
        #expect(store.lastError == nil)
    }

    @Test func putAuthSendsTheSecretAndKeepsOnlyTheHint() async throws {
        context.insert(AgentInstanceRecord(id: "a1", name: "Bot"))
        let api = StubbedAPI { request in
            let body = (try? JSONSerialization.jsonObject(with: agentRequestBody(request))) as? [String: String]
            let isRight = request.httpMethod == "PUT" && request.url?.path == "/api/v1/agent/instances/a1/auth"
                && body == ["secret": "sk-secret", "hint": "hint"]
            return StubRegistry.Reply(status: isRight ? 200 : 400, body: Data("{}".utf8))
        }
        let store = AgentInstanceStore(
            client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { "eyJ.session" }),
            tokens: FakeTokens("sk-ar-test"), context: context)
        await store.putAuth(id: "a1", secret: "sk-secret", hint: "hint")
        #expect(store.lastError == nil && store.instances.first?.authHint == "hint")
        #expect(try record("a1")?.authConfigured == true)
        await store.putAuth(id: "a1", secret: "wrong")
        #expect(store.lastError == "Request failed (HTTP 400).")
    }

    @Test func signedOutAndSessionErrorsAreReportedWithoutARequest() async throws {
        let signedOut = makeStore(tokens: FakeTokens(nil))
        await signedOut.sync()
        #expect(signedOut.lastError == AnyRouterError.signedOut.errorDescription)
        let api = server.makeAPI()
        let noSession = AgentInstanceStore(
            client: AgentInstancesClient(
                config: api.config, session: api.session, sessionToken: { throw ClerkSignInFailure.message("ended") }),
            tokens: FakeTokens("sk-ar-test"), context: context)
        await noSession.sync()
        #expect(noSession.lastError == AgentInstancesClient.sessionNeededText)
        #expect(server.requests.isEmpty)
    }
}
