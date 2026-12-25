import Foundation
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

struct AgentInstancesClientTests {
    private final class Seen: @unchecked Sendable {
        var method: String?
        var path: String?
        var auth: String?
        var body: [String: String]?
    }

    private let tokens = FakeTokens("sk-ar-test")

    private func client(_ api: StubbedAPI) -> AgentInstancesClient {
        AgentInstancesClient(config: api.config, session: api.session, sessionToken: { "eyJ.session" })
    }

    @Test func listDecodesSummariesTheCursorAndSendsTheSessionToken() async throws {
        let page = ##"""
        {"items":[
          {"id":"a1","name":"Bot A","description":"First","authConfigured":true,"createdAt":1700000000000,"updatedAt":1700000001000},
          {"id":"a2","name":"Bot B","updatedAt":5}
        ],"nextCursor":"cursor-2"}
        """##
        let api = StubbedAPI { request in
            let ok = request.url?.path == "/api/v1/agent/instances" && request.httpMethod == "GET"
                && request.value(forHTTPHeaderField: "Authorization") == "Bearer eyJ.session"
                && (request.url?.query ?? "").contains("limit=100")
            guard ok else { return StubRegistry.Reply(status: 400) }
            return StubRegistry.Reply(body: Data(page.utf8))
        }

        let result = try await client(api).list(tokens: tokens)
        #expect(result.items == [
            AgentInstanceSummary(id: "a1", name: "Bot A", updatedAt: 1700000001000),
            AgentInstanceSummary(id: "a2", name: "Bot B", updatedAt: 5),
        ])
        #expect(result.nextCursor == "cursor-2")
    }

    @Test func aSummaryDoesNotDecodeAsAnInstance() throws {
        #expect(throws: AnyRouterError.badResponse) {
            _ = try AgentInstancesClient.decodeInstance(Data(##"{"id":"a1","name":"Bot","updatedAt":5}"##.utf8))
        }
        let sparse = try AgentInstancesClient.decodeInstance(Data(##"{"id":"a1","name":"Bot","config":{}}"##.utf8))
        #expect(sparse == AgentInstanceDTO(id: "a1", name: "Bot"))
    }

    @Test func listSendsTheCursorAndPagesAppend() async throws {
        let firstPage = ##"{"items":[{"id":"a1","name":"One","updatedAt":1}],"nextCursor":"c2"}"##
        let secondPage = ##"{"items":[{"id":"a2","name":"Two","updatedAt":1}],"nextCursor":null}"##
        let api = StubbedAPI { request in
            let query = request.url?.query ?? ""
            guard request.url?.path == "/api/v1/agent/instances", request.httpMethod == "GET",
                  request.value(forHTTPHeaderField: "Authorization") == "Bearer eyJ.session" else {
                return StubRegistry.Reply(status: 400)
            }
            if query.contains("cursor=c2") {
                return StubRegistry.Reply(body: Data(secondPage.utf8))
            }
            return StubRegistry.Reply(body: Data(firstPage.utf8))
        }

        let c = client(api)
        let page1 = try await c.list(tokens: tokens)
        #expect(page1.items.map(\.id) == ["a1"] && page1.nextCursor == "c2")
        let page2 = try await c.list(limit: 100, cursor: page1.nextCursor, tokens: tokens)
        #expect(page2.items.map(\.id) == ["a2"] && page2.nextCursor == nil)

        var appended = page1.items
        appended.append(contentsOf: page2.items)
        #expect(appended.map(\.id) == ["a1", "a2"])
    }

    @Test func createPostsTheClientUUIDAndReturnsTheInstance() async throws {
        let dto = AgentInstanceDTO(
            id: "11111111-1111-1111-1111-111111111111", name: "New Bot", description: "d",
            config: ["k": .string("v")], metadata: ["m": .bool(true)],
            createdAt: 1, updatedAt: 2)
        let expectedBody = try AgentInstancesClient.createBody(dto)

        let api = StubbedAPI { request in
            let ok = request.url?.path == "/api/v1/agent/instances" && request.httpMethod == "POST"
                && request.value(forHTTPHeaderField: "Authorization") == "Bearer eyJ.session"
                && request.value(forHTTPHeaderField: "Content-Type") == "application/json"
                && readBody(request) == expectedBody
            guard ok else {
                return StubRegistry.Reply(status: 400, body: Data(##"{"error":{"message":"bad"}}"##.utf8))
            }
            let answer = ##"""
            {"id":"11111111-1111-1111-1111-111111111111","name":"New Bot","description":"d",
             "config":{"k":"v"},"metadata":{"m":true},"authConfigured":false,
             "createdAt":1,"updatedAt":2}
            """##
            return StubRegistry.Reply(status: 201, body: Data(answer.utf8))
        }

        let created = try await client(api).create(dto, tokens: tokens)
        #expect(created.id == dto.id && created.name == "New Bot" && created.description == "d")
        #expect(created.config == ["k": .string("v")] && created.metadata == ["m": .bool(true)])
    }

    @Test func updatePatchesTheInstanceDocument() async throws {
        let dto = AgentInstanceDTO(id: "a1", name: "Renamed", config: ["x": .number(1)], updatedAt: 5)
        let expectedBody = try AgentInstancesClient.patchBody(dto)

        let api = StubbedAPI { request in
            let ok = request.url?.path == "/api/v1/agent/instances/a1" && request.httpMethod == "PATCH"
                && request.value(forHTTPHeaderField: "Authorization") == "Bearer eyJ.session"
                && readBody(request) == expectedBody
            guard ok else { return StubRegistry.Reply(status: 400) }
            return StubRegistry.Reply(body: Data(##"{"id":"a1","name":"Renamed","config":{"x":1},"updatedAt":6}"##.utf8))
        }

        let updated = try await client(api).update(id: "a1", patch: dto, tokens: tokens)
        #expect(updated.name == "Renamed" && updated.updatedAt == 6 && updated.config == ["x": .number(1)])
    }

    @Test func aNewAgentNamesItsStatusOnlyWhenItIsPaused() throws {
        func status(_ body: Data) throws -> JSONValue? { try JSONDecoder().decode([String: JSONValue].self, from: body)["status"] }
        var dto = AgentInstanceDTO(id: "a1", name: "Bot")
        #expect(try status(AgentInstancesClient.createBody(dto)) == nil)
        #expect(try status(AgentInstancesClient.patchBody(dto)) == .string("active"))
        dto.status = .paused
        #expect(try status(AgentInstancesClient.createBody(dto)) == .string("paused"))
    }

    @Test func getFetchesOneInstance() async throws {
        let api = StubbedAPI { request in
            guard request.url?.path == "/api/v1/agent/instances/a1" && request.httpMethod == "GET" else {
                return StubRegistry.Reply(status: 400)
            }
            return StubRegistry.Reply(body: Data(##"{"id":"a1","name":"One","config":{}}"##.utf8))
        }
        let one = try await client(api).get(id: "a1", tokens: tokens)
        #expect(one.id == "a1" && one.name == "One")
    }

    @Test func deleteSendsDeleteAndAcceptsAnEmptyAnswer() async throws {
        let seen = Seen()
        let api = StubbedAPI { request in
            seen.method = request.httpMethod
            seen.path = request.url?.path
            seen.auth = request.value(forHTTPHeaderField: "Authorization")
            return StubRegistry.Reply(status: 204, body: Data())
        }
        try await client(api).delete(id: "a1", tokens: tokens)
        #expect(seen.method == "DELETE" && seen.path == "/api/v1/agent/instances/a1")
        #expect(seen.auth == "Bearer eyJ.session")
    }

    @Test func putAuthUsesPutSecretAndHintAndTheDTONeverCarriesASecret() async throws {
        let seen = Seen()
        let api = StubbedAPI { request in
            seen.method = request.httpMethod
            seen.path = request.url?.path
            seen.auth = request.value(forHTTPHeaderField: "Authorization")
            seen.body = (try? JSONSerialization.jsonObject(with: readBody(request))) as? [String: String]
            return StubRegistry.Reply(
                status: 200, body: Data(##"{"ok":true,"authConfigured":true,"authHint":"****"}"##.utf8))
        }

        try await client(api).putAuth(id: "a1", secret: "sk-secret-xyz", hint: "work key", tokens: tokens)
        #expect(seen.method == "PUT" && seen.path == "/api/v1/agent/instances/a1/auth")
        #expect(seen.auth == "Bearer eyJ.session")
        #expect(seen.body == ["secret": "sk-secret-xyz", "hint": "work key"])

        // The DTO has no secret/ciphertext field: encoding one never writes those keys.
        let dto = AgentInstanceDTO(id: "a1", name: "Bot", authConfigured: true, authHint: "****")
        let text = String(decoding: try JSONEncoder().encode(dto), as: UTF8.self)
        #expect(!text.contains("secret") && !text.contains("ciphertext"))

        // A payload that wrongly includes a secret is ignored, not stored.
        let leaked = Data(##"{"id":"a1","name":"Bot","config":{},"secret":"leak","ciphertext":"abc"}"##.utf8)
        let decoded = try JSONDecoder().decode(AgentInstanceDTO.self, from: leaked)
        #expect(decoded.id == "a1" && decoded.name == "Bot" && decoded.authHint == nil)
    }

    @Test func noKeyMeansSignedOutAndNoRequest() async {
        let api = StubbedAPI { _ in
            Issue.record("no request without a key")
            return StubRegistry.Reply(status: 500)
        }
        await #expect(throws: AnyRouterError.signedOut) {
            try await client(api).list(tokens: FakeTokens(nil))
        }
    }

    @Test func aSessionThatCannotBeReadIsSessionNeededWithoutARequest() async {
        let api = StubbedAPI { _ in
            Issue.record("no request without a session token")
            return StubRegistry.Reply(status: 500)
        }
        let c = AgentInstancesClient(
            config: api.config, session: api.session,
            sessionToken: { throw ClerkSignInFailure.message("ended") })
        await #expect(throws: AgentInstancesClient.SessionNeeded()) {
            try await c.list(tokens: tokens)
        }
    }

    @Test func a401IsSessionNeededAndOtherErrorsKeepTheExistingShape() async {
        let unauthorized = StubbedAPI { _ in
            StubRegistry.Reply(status: 401, body: Data(##"{"error":{"message":"nope"}}"##.utf8))
        }
        await #expect(throws: AgentInstancesClient.SessionNeeded()) {
            try await client(unauthorized).list(tokens: tokens)
        }

        let forbidden = StubbedAPI { _ in
            StubRegistry.Reply(
                status: 403, body: Data(##"{"error":{"message":"A Clerk session is required"}}"##.utf8))
        }
        await #expect(throws: AnyRouterError.http(status: 403, message: "A Clerk session is required")) {
            try await client(forbidden).list(tokens: tokens)
        }

        let serverError = StubbedAPI { _ in
            StubRegistry.Reply(status: 500, body: Data(##"{"error":{"message":"Boom"}}"##.utf8))
        }
        await #expect(throws: AnyRouterError.http(status: 500, message: "Boom")) {
            try await client(serverError).list(tokens: tokens)
        }
    }

    // MARK: - Account and versions

    @Test func theAccountIsReadFromTheSessionToken() async throws {
        let account = try await AgentInstancesClient(sessionToken: { agentSession("user_2?>") }).accountID()
        #expect(account == "user_2?>")
        for token in ["eyJ.session", "a.%%%.c", "a.e30.c"] {
            #expect(AgentInstancesClient.accountID(of: token) == nil)
            await #expect(throws: AgentInstancesClient.SessionNeeded()) {
                try await AgentInstancesClient(sessionToken: { token }).accountID()
            }
        }
    }

    @Test func aSessionOfAnotherAccountSendsNothing() async throws {
        let api = StubbedAPI { _ in
            Issue.record("no request for another account")
            return StubRegistry.Reply(status: 500)
        }
        let client = AgentInstancesClient(config: api.config, session: api.session, sessionToken: { agentSession("user_b") })
        await #expect(throws: AgentInstancesClient.AccountChanged()) {
            try await client.acting(as: "user_a").list(tokens: tokens)
        }
        #expect(!AgentInstancesClient.AccountChanged().localizedDescription.isEmpty)
    }

    @Test func aPatchNamesTheVersionItWasMadeOnAndAConflictHasItsOwnError() async throws {
        let dto = AgentInstanceDTO(id: "a1", name: "Bot")
        let body = try JSONDecoder().decode([String: JSONValue].self, from: AgentInstancesClient.patchBody(dto, baseUpdatedAt: 7))
        #expect(body["baseUpdatedAt"] == .number(7))
        let api = StubbedAPI { _ in
            StubRegistry.Reply(status: 409, body: Data(##"{"error":{"code":"agent_conflict","message":"Changed"}}"##.utf8))
        }
        let refusal = AgentRefused(code: .agentConflict, message: "Changed")
        await #expect(throws: refusal) { try await client(api).update(id: "a1", patch: dto, baseUpdatedAt: 7, tokens: tokens) }
        #expect(refusal.localizedDescription == "Changed")
        #expect(AgentRefused.read(Data(##"{"error":{"code":"other"}}"##.utf8), status: 409) == nil)
    }

    /// The two answers with 429 are different things: too many changes in a minute, and an agent at its limit of runs a day.
    @Test func tooManyRequestsSayHowLongToWaitAndTheRunLimitStaysARefusal() async {
        func client(_ code: String, _ retryAfter: String?) -> AgentInstancesClient {
            let api = StubbedAPI { _ in
                StubRegistry.Reply(
                    status: 429, body: Data(#"{"error":{"code":"\#(code)","message":"Slow down"}}"#.utf8),
                    headers: retryAfter.map { ["Retry-After": $0] } ?? [:])
            }
            return self.client(api)
        }
        let waits: [(header: String?, seconds: TimeInterval)] = [
            ("60", 60), ("0", 1), ("999999", 3_600), (nil, 300), ("Wed, 21 Oct 2026 07:28:00 GMT", 300),
        ]
        for wait in waits {
            #expect(AgentRateLimited(retryAfter: wait.header).wait == wait.seconds)
            await #expect(throws: AgentRateLimited(retryAfter: wait.header)) {
                try await client("rate_limited", wait.header).delete(id: "a1", tokens: tokens)
            }
        }
        await #expect(throws: AgentRefused(code: .runLimit, message: "Slow down")) {
            try await client("agent_run_limit", "60").delete(id: "a1", tokens: tokens)
        }
        #expect(AgentRateLimited(retryAfter: nil).localizedDescription.contains("Try again"))
    }

    @Test func aBodyThatIsTooLargeHasItsOwnErrorWithOrWithoutTheCode() async {
        for body in [#"{"error":{"code":"request_too_large","message":"Too large"}}"#, "<html>"] {
            let api = StubbedAPI { _ in StubRegistry.Reply(status: 413, body: Data(body.utf8)) }
            do {
                try await client(api).delete(id: "a1", tokens: tokens)
                Issue.record("A 413 is not a success.")
            } catch {
                #expect((error as? AgentRefused)?.code == .tooLarge)
            }
        }
    }

    @Test func theDefaultClientTalksToAnyRouter() {
        #expect(
            AgentInstancesClient(sessionToken: { "eyJ.session" }).config.baseURL
                == AnyRouterConfig.standard.baseURL)
    }

    @Test func bodySerializesEveryJSONValueKindAndSendsTheDocumentFields() throws {
        let dto = AgentInstanceDTO(
            id: "11111111-1111-1111-1111-111111111111", name: "Bot", description: "d", icon: "i",
            modelRef: "anyrouter/auto",
            config: [
                "null": .null, "bool": .bool(true), "num": .number(1.5), "str": .string("s"),
                "arr": .array([.string("x")]),
                "obj": .object(["a": .string("b")]),
            ],
            metadata: ["n": .null], createdAt: 1, updatedAt: 2)
        let data = try AgentInstancesClient.patchBody(dto)
        let raw = try JSONSerialization.jsonObject(with: data)
        let body = try #require(raw as? [String: Any])
        #expect(body["description"] as? String == "d")
        #expect(body["icon"] as? String == "i")
        #expect(body["modelRef"] as? String == "anyrouter/auto")
        let config = try #require(body["config"] as? [String: Any])
        #expect(config["null"] is NSNull)
        #expect((config["bool"] as? Bool) == true)
        #expect((config["num"] as? Double) == 1.5)
        #expect(config["str"] as? String == "s")
        #expect((config["arr"] as? [Any])?.count == 1)
        #expect((config["obj"] as? [String: Any])?["a"] as? String == "b")
        #expect(body["memory"] == nil, "memory is not part of the instance document")
        #expect((body["metadata"] as? [String: Any])?["n"] is NSNull)
    }

    @Test func decodeFailuresThrowBadResponseAndMissingDocumentsDefault() throws {
        #expect(throws: AnyRouterError.badResponse) {
            _ = try AgentInstancesClient.decodeInstance(Data("not json".utf8))
        }
        #expect(throws: AnyRouterError.badResponse) {
            _ = try AgentInstancesClient.decodePage(Data("[]".utf8))
        }
        let emptyCursor = try AgentInstancesClient.decodePage(
            Data(##"{"items":[{"id":"a1","name":"A","updatedAt":1}],"nextCursor":""}"##.utf8))
        #expect(emptyCursor.nextCursor == nil)
        let noItems = try AgentInstancesClient.decodePage(Data(#"{}"#.utf8))
        #expect(noItems.items.isEmpty && noItems.nextCursor == nil)
    }

    @Test func putAuthWithoutHintSendsOnlyTheSecret() async throws {
        let seen = Seen()
        let api = StubbedAPI { request in
            seen.body = (try? JSONSerialization.jsonObject(with: readBody(request))) as? [String: String]
            return StubRegistry.Reply(status: 200, body: Data("{}".utf8))
        }
        try await client(api).putAuth(id: "a1", secret: "sk-only", tokens: tokens)
        #expect(seen.body == ["secret": "sk-only"])
    }

    @Test func constantsAreStable() {
        #expect(AgentInstancesClient.pageSize == 100)
        #expect(AgentInstancesClient.maxPages == 10)
    }

    @Test func aMissingSessionTellsThePersonWhatToDo() {
        #expect(!AgentInstancesClient.sessionNeededText.isEmpty)
        #expect(AgentInstancesClient.SessionNeeded().localizedDescription == AgentInstancesClient.sessionNeededText)
    }
}
