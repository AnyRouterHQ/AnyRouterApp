import XCTest

@testable import AnyRouter

final class ModelsDecodingTests: XCTestCase {
    private let json = """
        {"object":"list","data":[
            {"id":"openai/gpt-5.4-mini","object":"model","provider":"OpenAI","category":"text",
              "context_length":128000,"capabilities":["chat","function-calling","vision"],
              "pricing":{"prompt":"10","completion":"30"}},
            {"id":"google/embed-1","category":"embedding","context_length":2048},
            {"id":"anyrouter/auto","name":"Auto","context_length":200000}
        ]}
        """

    func testDecodesChatModelsOnly() throws {
        let response = try JSONDecoder().decode(ModelsResponse.self, from: Data(json.utf8))
        let models = response.descriptors(usable: true)
        XCTAssertEqual(models.map(\.id), ["anyrouter/openai/gpt-5.4-mini", "anyrouter/anyrouter/auto"])
        XCTAssertEqual(models[0].contextLength, 128000)
        // `function-calling` also reads as `tools`, which is what the chat screen asks for.
        XCTAssertEqual(models[0].capabilities, ModelCapabilities(["chat", "function-calling", "vision", "tools"]))
        XCTAssertEqual(models[0].displayName, "openai/gpt-5.4-mini")
        XCTAssertEqual(models[1].displayName, "Auto")
        XCTAssertEqual(models[1].capabilities, [.chat])
        XCTAssertTrue(models.allSatisfy { $0.source == .anyrouter })
    }

    func testDescriptionBecomesTheSummary() throws {
        let body = """
            {"data":[{"id":"anyrouter/coding","name":"AnyRouter Coding","description":"Routes coding work."},
                     {"id":"openai/gpt-5","name":"GPT-5"}]}
            """
        let models = try JSONDecoder().decode(ModelsResponse.self, from: Data(body.utf8)).descriptors(usable: true)
        XCTAssertEqual(models[0].summary, "Routes coding work.")
        XCTAssertNil(models[1].summary)
    }

    /// The Thinking switch asks for a high effort, so a model gets it only when that is a level it takes and more than it
    /// uses by itself. An entry whose `reasoning` cannot be read stays in the list.
    func testOnlyAModelThatAHighEffortChangesHasTheThinkingSwitch() throws {
        let effort = #""supported_parameters":["tools","reasoning_effort"]"#
        let levels = #""levels":["low","medium","high"]"#
        let body = """
            {"data":[{"id":"a/effort",\(effort)},
                     {"id":"anyrouter/auto",\(effort)},
                     {"id":"a/medium",\(effort),"reasoning":{\(levels),"default":"medium"}},
                     {"id":"a/unreadable",\(effort),"reasoning":true},
                     {"id":"a/high-already",\(effort),"reasoning":{\(levels),"default":"high"}},
                     {"id":"a/default-unknown",\(effort),"reasoning":{\(levels)}},
                     {"id":"a/no-high",\(effort),"reasoning":{"levels":["low","medium"],"default":"low"}},
                     {"id":"anthropic/ignores-it",\(effort)},
                     {"id":"a/only-reasoning","supported_parameters":["reasoning","include_reasoning"]},
                     {"id":"a/says-nothing"}]}
            """
        let models = try JSONDecoder().decode(ModelsResponse.self, from: Data(body.utf8)).descriptors(usable: true)
        XCTAssertEqual(models.count, 10)
        let switched = models.filter { $0.cloud?.thinkingEffort == "high" }.map(\.wireID)
        XCTAssertEqual(switched, ["a/effort", "anyrouter/auto", "a/medium", "a/unreadable"])
        XCTAssertEqual(models.filter { $0.cloud?.thinkingEffort != nil }.count, switched.count)
    }

    func testSignedOutModelsAreNotUsable() throws {
        let response = try JSONDecoder().decode(ModelsResponse.self, from: Data(json.utf8))
        XCTAssertTrue(response.descriptors(usable: false).allSatisfy { !$0.isInstalled })
    }

    func testChatRequestShape() throws {
        let engine = AnyRouterEngine(tokens: KeychainStore(backing: InMemoryBacking()))
        let model = ModelDescriptor(
            id: "anyrouter/openai/gpt-5.4-mini", source: .anyrouter, displayName: "m",
            contextLength: nil, capabilities: [.chat], sizeBytes: nil, isInstalled: true)
        let message = ModelMessage(id: UUID(), role: .user, content: "hi", createdAt: Date())
        let request = try engine.makeChatRequest(
            key: "sk-ar-v1-test", model: model, prompt: ModelPrompt(system: "Be brief.", messages: [message]), params: GenerationParams())

        XCTAssertEqual(request.url?.absoluteString, "https://anyrouter.dev/api/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-ar-v1-test")
        XCTAssertNotNil(request.value(forHTTPHeaderField: "HTTP-Referer"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-AnyRouter-Title"), "AnyRouter for iOS")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "openai/gpt-5.4-mini")
        XCTAssertEqual(body["stream"] as? Bool, true)
        let wire = try XCTUnwrap(body["messages"] as? [[String: String]])
        XCTAssertEqual(wire.map { $0["role"] }, ["system", "user"])
    }

    func testErrorMessageExtraction() {
        XCTAssertEqual(
            AnyRouterError.message(from: Data(#"{"error":{"message":"Invalid key"}}"#.utf8), status: 401), "Invalid key")
        XCTAssertEqual(
            AnyRouterError.message(from: Data(#"{"error":"invalid_grant","error_description":"Code expired"}"#.utf8), status: 400),
            "Code expired")
        XCTAssertEqual(AnyRouterError.message(from: Data(), status: 502), "Request failed (HTTP 502).")
    }

    func testRequireSuccessThrowsHTTPErrorWithBodyMessageOutside2xx() throws {
        try AnyRouterError.requireSuccess(Data(), status: 200)
        try AnyRouterError.requireSuccess(Data(), status: 299)
        XCTAssertThrowsError(
            try AnyRouterError.requireSuccess(Data(#"{"error":{"message":"Nope"}}"#.utf8), status: 403)
        ) { XCTAssertEqual($0 as? AnyRouterError, .http(status: 403, message: "Nope")) }
        XCTAssertThrowsError(try AnyRouterError.requireSuccess(Data(), status: 300)) {
            XCTAssertEqual($0 as? AnyRouterError, .http(status: 300, message: "Request failed (HTTP 300)."))
        }
    }
}
