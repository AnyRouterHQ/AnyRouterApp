import Foundation
import Testing
@testable import AnyRouter

final class FakeTokens: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var current: String?
    private var clears = 0

    init(_ token: String?) { current = token }

    func token() -> String? { lock.withLock { current } }
    func clear() { lock.withLock { current = nil; clears += 1 } }
    var clearCount: Int { lock.withLock { clears } }
}

private func json(_ text: String, status: Int = 200) -> StubRegistry.Reply {
    StubRegistry.Reply(status: status, body: Data(text.utf8))
}

private func sse(_ payloads: [String], status: Int = 200) -> StubRegistry.Reply {
    json(payloads.map { "data: \($0)\n\n" }.joined(), status: status)
}

private func chunk(_ text: String) -> String { #"{"choices":[{"delta":{"content":"\#(text)"}}]}"# }

private func collect(_ stream: AsyncThrowingStream<ModelPart, Error>) async -> (deltas: [ModelPart], error: Error?) {
    var deltas: [ModelPart] = []
    do {
        for try await delta in stream { deltas.append(delta) }
        return (deltas, nil)
    } catch {
        return (deltas, error)
    }
}

private let model = testModel(id: "anyrouter/openai/mini", source: .anyrouter)

struct AnyRouterEngineModelsTests {
    private let body = #"{"data":[{"id":"openai/mini","category":"text"},{"id":"x/embed","category":"embedding"}]}"#

    @Test func signedInUserGetsUsableChatModelsAndTheirKeyIsSent() async throws {
        let seen = Flag()
        let api = StubbedAPI { request in
            seen.value = request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ar-1"
            return json(body)
        }
        let engine = AnyRouterEngine(tokens: FakeTokens("sk-ar-1"), config: api.config, session: api.session)
        let models = try await engine.availableModels()
        #expect(models.map(\.id) == ["anyrouter/openai/mini"])
        #expect(models.allSatisfy { $0.isInstalled })
        #expect(seen.value)
    }

    @Test func signedOutUserSeesModelsButCannotUseThemAndSendsNoKey() async throws {
        let leaked = Flag()
        let api = StubbedAPI { request in
            leaked.value = request.value(forHTTPHeaderField: "Authorization") != nil
            return json(body)
        }
        let engine = AnyRouterEngine(tokens: FakeTokens(nil), config: api.config, session: api.session)
        let models = try await engine.availableModels()
        #expect(models.count == 1)
        #expect(models.allSatisfy { !$0.isInstalled })
        #expect(!leaked.value)
    }

    @Test func rejectedKeyIsClearedAndReported() async {
        let tokens = FakeTokens("sk-ar-old")
        let notified = Flag()
        let api = StubbedAPI { _ in json(#"{"error":{"message":"Key revoked"}}"#, status: 401) }
        let engine = AnyRouterEngine(tokens: tokens, config: api.config, session: api.session) { notified.value = true }
        do {
            _ = try await engine.availableModels()
            Issue.record("expected an error")
        } catch {
            #expect(error as? AnyRouterError == .http(status: 401, message: "Key revoked"))
        }
        #expect(tokens.token() == nil)
        #expect(notified.value)
    }

    @Test func unauthorizedWithoutKeyDoesNotTouchSignInState() async {
        let tokens = FakeTokens(nil)
        let notified = Flag()
        let api = StubbedAPI { _ in json("{}", status: 401) }
        let engine = AnyRouterEngine(tokens: tokens, config: api.config, session: api.session) { notified.value = true }
        _ = try? await engine.availableModels()
        #expect(tokens.clearCount == 0)
        #expect(!notified.value)
    }

    @Test func serverErrorSurfacesItsMessage() async {
        let api = StubbedAPI { _ in json("", status: 502) }
        let engine = AnyRouterEngine(tokens: FakeTokens("k"), config: api.config, session: api.session)
        do {
            _ = try await engine.availableModels()
            Issue.record("expected an error")
        } catch {
            #expect(error as? AnyRouterError == .http(status: 502, message: "Request failed (HTTP 502)."))
        }
    }
}

struct AnyRouterEngineStreamTests {
    private func engine(_ api: StubbedAPI, tokens: FakeTokens = FakeTokens("sk-ar-1"),
                        onUnauthorized: @escaping @Sendable () async -> Void = {}) -> AnyRouterEngine {
        AnyRouterEngine(tokens: tokens, config: api.config, session: api.session, onUnauthorized: onUnauthorized)
    }

    private func run(_ engine: AnyRouterEngine) async -> (deltas: [ModelPart], error: Error?) {
        await collect(engine.model(for: model).stream(ModelRequest(prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "hi")]))))
    }

    @Test func streamsTextUsageAndDone() async {
        let api = StubbedAPI { _ in
            sse([chunk("Hel"), chunk("lo"), #"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#,
                 #"{"choices":[],"usage":{"prompt_tokens":4,"completion_tokens":2}}"#, "[DONE]"])
        }
        let result = await run(engine(api))
        #expect(result.error == nil)
        #expect(result.deltas == [.text("Hel"), .text("lo"), .usage(Usage(input: 4, output: 2)), .finish(reason: "stop")])
    }

    @Test func connectionEndingWithoutDoneStillFinishesTheAnswer() async {
        let api = StubbedAPI { _ in
            // The last event has no blank line after it and there is no [DONE].
            StubRegistry.Reply(body: Data("data: \(chunk("a"))\n\ndata: \(chunk("b"))".utf8))
        }
        let result = await run(engine(api))
        #expect(result.error == nil)
        #expect(result.deltas == [.text("a"), .text("b"), .finish(reason: nil)])
    }

    @Test func requestCarriesModelAndKey() async {
        let ok = Flag()
        let api = StubbedAPI { request in
            ok.value = request.url?.path == "/api/v1/chat/completions"
                && request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ar-1"
            return sse(["[DONE]"])
        }
        _ = await run(engine(api))
        #expect(ok.value)
    }

    @Test func signedOutUserGetsASignInErrorAndNoRequest() async {
        let hit = Flag()
        let api = StubbedAPI { _ in hit.value = true; return sse(["[DONE]"]) }
        let result = await run(engine(api, tokens: FakeTokens(nil)))
        #expect(result.error as? AnyRouterError == .signedOut)
        #expect(!hit.value)
    }

    @Test func expiredKeyDuringChatSignsTheUserOut() async {
        let tokens = FakeTokens("sk-ar-1")
        let notified = Flag()
        let api = StubbedAPI { _ in json(#"{"error":{"message":"expired"}}"#, status: 401) }
        let result = await run(engine(api, tokens: tokens) { notified.value = true })
        #expect(result.error as? AnyRouterError == .signedOut)
        #expect(tokens.token() == nil)
        #expect(notified.value)
    }

    @Test func httpErrorShowsServerMessage() async {
        let api = StubbedAPI { _ in json(#"{"error":{"message":"Out of credits"}}"#, status: 402) }
        let result = await run(engine(api))
        #expect(result.error as? AnyRouterError == .http(status: 402, message: "Out of credits"))
    }

    @Test func hugeErrorBodyIsCappedAndStillReported() async {
        let api = StubbedAPI { _ in json(String(repeating: "x", count: 40_000), status: 500) }
        let result = await run(engine(api))
        #expect(result.error as? AnyRouterError == .http(status: 500, message: "Request failed (HTTP 500)."))
    }

    @Test func errorChunkMidStreamKeepsEarlierTextThenFails() async {
        let api = StubbedAPI { _ in sse([chunk("ok"), #"{"error":{"message":"boom"}}"#]) }
        let result = await run(engine(api))
        #expect(result.deltas == [.text("ok")])
        #expect(result.error as? AnyRouterError == .stream("boom"))
    }

    @Test func transportFailureIsReported() async {
        // No handler registered for this host: the stub fails the connection.
        let session = StubbedAPI { _ in json("") }.session
        let config = AnyRouterConfig(baseURL: URL(string: "https://nobody-\(UUID().uuidString.lowercased()).test/api/v1")!)
        let result = await run(AnyRouterEngine(tokens: FakeTokens("k"), config: config, session: session))
        #expect((result.error as? URLError)?.code == .cannotFindHost)
    }

    @Test func droppingTheConsumerClosesTheConnection() async throws {
        let started = Flag()
        let api = StubbedAPI { _ in
            started.value = true
            return StubRegistry.Reply(hangs: true)
        }
        let sut = engine(api)
        let consumer = Task {
            for try await _ in sut.model(for: model).stream(ModelRequest(prompt: ModelPrompt(messages: []))) {}
        }
        for _ in 0..<500 where !started.value { try await Task.sleep(for: .milliseconds(10)) }
        #expect(started.value)
        try await Task.sleep(for: .milliseconds(100))
        consumer.cancel()
        _ = await consumer.result
        for _ in 0..<500 where !StubRegistry.shared.wasStopped(host: api.host) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(StubRegistry.shared.wasStopped(host: api.host))
    }
}

private final class GoldenBodyAnchor {}

struct AnyRouterRequestTests {
    @Test func maxTokensAndSystemPromptReachTheWire() throws {
        let engine = AnyRouterEngine(tokens: FakeTokens("k"))
        var params = GenerationParams()
        params.maxTokens = 64
        let request = try engine.makeChatRequest(
            key: "k", model: model, prompt: ModelPrompt(system: "Be brief.", messages: [ModelMessage(role: .user, content: "hi")]), params: params)
        let data = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["max_tokens"] as? Int == 64)
        #expect((body["messages"] as? [[String: String]])?.first?["content"] == "Be brief.")
    }

    @Test func emptySystemPromptIsNotSent() throws {
        let engine = AnyRouterEngine(tokens: FakeTokens("k"))
        let request = try engine.makeChatRequest(
            key: "k", model: model, prompt: ModelPrompt(system: "", messages: [ModelMessage(role: .user, content: "hi")]), params: GenerationParams())
        let data = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((body["messages"] as? [[String: String]])?.map { $0["role"] } == ["user"])
        #expect(body["max_tokens"] == nil)
    }

    /// The body is written with sorted keys, its tool schemas included, so the same request is the same bytes in every
    /// process and the provider's prompt cache can reuse it (agent v2 U10). Swift orders a dictionary's keys by a seed
    /// taken from its storage, so without them the order can differ even inside one process.
    @Test func theBodyBytesEqualTheGoldenFileWithSortedKeys() throws {
        let engine = AnyRouterEngine(tokens: FakeTokens("k"))
        var params = GenerationParams()
        params.temperature = 0.5
        params.topP = 0.5
        params.maxTokens = 64
        let schema: JSONSchema = #"{"type":"object","properties":{"b":{"type":"string"},"a":{"type":"number"}},"required":["b"]}"#
        let tool = ToolSpec(name: "calc", title: nil, description: "Add two numbers", schema: schema, isReadOnly: true)
        let url = try #require(Bundle(for: GoldenBodyAnchor.self).url(forResource: "chat-request-sorted-keys", withExtension: "json"))
        let golden = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
        for _ in 0..<20 {
            let request = try engine.makeChatRequest(
                key: "k", model: model, prompt: ModelPrompt(system: "Be brief.", messages: [ModelMessage(role: .user, content: "Xin chào")]),
                params: params, tools: [tool])
            let body = try #require(request.httpBody)
            #expect(String(decoding: body, as: UTF8.self) == golden)
        }
    }

    /// The Thinking switch is one more field, and only when it is on for a model that takes it. Off is the bytes that a
    /// model without the switch gets, so nothing changes for a person who never touches it.
    @Test func theThinkingSwitchAddsOnlyTheEffort() throws {
        let engine = AnyRouterEngine(tokens: FakeTokens("k"))
        let prompt = ModelPrompt(system: "Be brief.", messages: [ModelMessage(role: .user, content: "Hi")])
        func body(_ model: ModelDescriptor, thinking: Bool) throws -> String {
            var params = GenerationParams()
            params.thinking = thinking
            let request = try engine.makeChatRequest(key: "k", model: model, prompt: prompt, params: params)
            return String(decoding: try #require(request.httpBody), as: UTF8.self)
        }
        let plain = cloudModel("openai/thinker", reasoning: true)
        let before = try body(plain, thinking: false)
        #expect(!before.contains("reasoning"))
        #expect(try body(thinkingCloudModel(), thinking: false) == before)
        #expect(try body(plain, thinking: true) == before, "a model that does not take the field is not sent it")
        let on = try body(thinkingCloudModel(), thinking: true)
        #expect(on.contains(#""reasoning_effort":"high","#))
        #expect(on.replacingOccurrences(of: #""reasoning_effort":"high","#, with: "") == before)
    }

    /// Device tools D1: a result's display is for the row. A reply sent again with its run is the same bytes with or
    /// without it, so the prompt cache keeps its prefix.
    @Test func whatARowShowsNeverReachesTheBody() throws {
        let engine = AnyRouterEngine(tokens: FakeTokens("k"))
        let question = ModelMessage(role: .user, content: "Show my beach photos")
        let thanks = ModelMessage(role: .user, content: "Thanks")
        let replyID = UUID()
        let call = ToolCall(id: "c1", name: "photos", argumentsJSON: #"{"query":"beach"}"#)
        func body(_ display: ToolDisplay?) throws -> String {
            let result = ToolResult(callID: "c1", name: "photos", text: "Found 2 photos.", isError: false, display: display)
            let rounds = [AgentRound(text: "", calls: [call], results: [result]), AgentRound(text: "Here they are.", calls: [], results: [])]
            let reply = ModelMessage(id: replyID, replaying: rounds, createdAt: question.createdAt)
            let request = try engine.makeChatRequest(
                key: "k", model: model, prompt: ModelPrompt(system: "Be brief.", messages: [question, reply, thanks]), params: GenerationParams())
            return String(decoding: try #require(request.httpBody), as: UTF8.self)
        }
        let plain = try body(nil)
        #expect(plain.contains("Found 2 photos."))
        let withPhotos = try body(.photos(["A1B2/L0/001"]))
        let withSettings = try body(.openSettings)
        #expect(withPhotos == plain)
        #expect(withSettings == plain)
    }

    @Test func modelIDWithoutOurPrefixPassesThrough() {
        #expect(AnyRouterEngine.wireModelID("openai/mini") == "openai/mini")
        #expect(AnyRouterEngine.wireModelID("anyrouter/openai/mini") == "openai/mini")
    }
}

struct AnyRouterErrorTests {
    @Test func everyErrorHasAUserFacingMessage() {
        #expect(AnyRouterError.signedOut.errorDescription == "Sign in with AnyRouter to use cloud models.")
        #expect(AnyRouterError.http(status: 500, message: "down").errorDescription == "down")
        #expect(AnyRouterError.stream("cut").errorDescription == "cut")
        #expect(AnyRouterError.badResponse.errorDescription == "AnyRouter returned an unexpected response.")
    }

    @Test func messageFallsBackThroughKnownShapes() {
        func message(_ text: String) -> String { AnyRouterError.message(from: Data(text.utf8), status: 400) }
        #expect(message(#"{"message":"top level"}"#) == "top level")
        #expect(message(#"{"error":"plain"}"#) == "plain")
        #expect(message(#"{"error":{"message":""}}"#) == "Request failed (HTTP 400).")
        #expect(message("[]") == "Request failed (HTTP 400).")
    }

    @Test func configVersionIsNeverEmpty() {
        #expect(!AnyRouterConfig.standard.version.isEmpty)
    }
}
