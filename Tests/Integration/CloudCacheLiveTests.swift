import XCTest

@testable import AnyRouter

final class CloudCacheLiveTests: XCTestCase {
    func testAnAnthropicModelReadsItsCacheOnTheSecondRequest() async throws {
        try await secondRequestReadsTheCache(modelID: "anyrouter/anthropic/claude-sonnet-4-6")
    }

    func testAnOpenAIModelReadsItsCacheOnTheSecondRequest() async throws {
        try await secondRequestReadsTheCache(modelID: "anyrouter/openai/gpt-5.4-mini")
    }

    private func secondRequestReadsTheCache(modelID: String) async throws {
        let key = ProcessInfo.processInfo.environment["ANYROUTER_E2E_API_KEY"] ?? ""
        try XCTSkipIf(key.isEmpty, "ANYROUTER_E2E_API_KEY is not set")
        let descriptor = ModelDescriptor(
            id: modelID, source: .anyrouter, displayName: modelID, contextLength: nil, capabilities: [.chat], sizeBytes: nil,
            isInstalled: true)
        let model = AnyRouterEngine(tokens: FakeTokens(key)).model(for: descriptor)
            .using(CloudCacheMiddleware(sessionID: UUID(), breakpoints: true))
        // About 2,000 tokens: past OpenAI's 1,024 and the minimum of a Sonnet-class model.
        let system = (1...130).map { "Rule \($0): answer in one short sentence and never repeat the question back." }
            .joined(separator: "\n")
        var settings = GenerationParams()
        settings.maxTokens = 16
        let request = ModelRequest(
            prompt: ModelPrompt(system: system, messages: [ModelMessage(role: .user, content: "Say OK.")]), settings: settings)
        var reads: [Int] = []
        for _ in 0..<2 {
            var read = 0
            for try await part in model.stream(request) {
                if case .usage(let usage) = part { read = usage.cacheRead }
            }
            reads.append(read)
        }
        // Token counts only, never the account or the reply.
        print("U16 live \(modelID): cacheRead per request \(reads)")
        XCTAssertGreaterThan(reads[1], 0, "the second identical request read nothing from the provider's cache")
    }
}
