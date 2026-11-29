import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 U16: a chat's id goes with each of its requests, and cache breakpoints only to Anthropic models with the
/// switch on.
struct CloudCacheMiddlewareTests {
    private let claude = testModel(id: "anyrouter/anthropic/claude-sonnet-4-6", source: .anyrouter)
    private let gpt = testModel(id: "anyrouter/openai/gpt-5.4-mini", source: .anyrouter)
    private let request = ModelRequest(prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "hi")]))

    @Test func everyModelGetsTheChatsIDAsItsSession() {
        let thread = UUID()
        let middleware = CloudCacheMiddleware(sessionID: thread)
        #expect(middleware.prepare(request, for: claude).sessionID == thread)
        #expect(middleware.prepare(request, for: gpt).sessionID == thread)
    }

    @Test func breakpointsGoOnlyToAnthropicModelsAndOnlyWithTheSwitchOn() {
        #expect(!CloudCacheMiddleware.breakpointsOn, "off until CloudCacheLiveTests passes")
        #expect(!CloudCacheMiddleware(sessionID: UUID()).prepare(request, for: claude).cacheBreakpoints)
        let on = CloudCacheMiddleware(sessionID: UUID(), breakpoints: true)
        #expect(on.prepare(request, for: claude).cacheBreakpoints)
        #expect(!on.prepare(request, for: gpt).cacheBreakpoints, "OpenAI caches on its own and reads no breakpoints")
        #expect(!on.prepare(request, for: testModel(id: "anyrouter/x/anthropic-like", source: .anyrouter)).cacheBreakpoints)
    }
}

/// How the hints go out in the request body.
struct CacheBreakpointWireTests {
    private let engine = AnyRouterEngine(tokens: FakeTokens("k"))
    private let claude = testModel(id: "anyrouter/anthropic/claude-sonnet-4-6", source: .anyrouter)
    private let prompt = ModelPrompt(
        system: "Be brief.",
        messages: [ModelMessage(role: .user, content: "Earlier"), ModelMessage(role: .assistant, content: "Sure"),
                   ModelMessage(role: .user, content: "Now")])

    private let thread = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    private func body(session: UUID? = nil, breakpoints: Bool = false) throws -> String {
        var params = GenerationParams()
        params.temperature = 0.5
        params.topP = 0.5
        let request = try engine.makeChatRequest(
            key: "k", model: claude, prompt: prompt, params: params, sessionID: session, cacheBreakpoints: breakpoints)
        return String(decoding: try #require(request.httpBody), as: UTF8.self)
    }

    /// The system text and the last message become text parts with `cache_control`; no other message gets one, and the
    /// keys stay sorted (U10).
    @Test func breakpointsMarkTheSystemTextAndTheLastMessageOnly() throws {
        let marked = try body(session: thread, breakpoints: true)
        #expect(marked == #"{"messages":[{"content":[{"cache_control":{"type":"ephemeral"},"text":"Be brief.","type":"text"}],"role":"system"},"#
            + #"{"content":"Earlier","role":"user"},{"content":"Sure","role":"assistant"},"#
            + #"{"content":[{"cache_control":{"type":"ephemeral"},"text":"Now","type":"text"}],"role":"user"}],"#
            + #""model":"anthropic/claude-sonnet-4-6","session_id":"00000000-0000-0000-0000-000000000001","stream":true,"stream_options":{"include_usage":true},"#
            + #""temperature":0.5,"top_p":0.5}"#)
    }

    @Test func aSessionAloneAddsOnlyItsID() throws {
        let plain = try body()
        let session = try body(session: thread)
        #expect(!plain.contains("session_id") && !plain.contains("cache_control"))
        #expect(session == plain.replacingOccurrences(of: #""model":"anthropic/claude-sonnet-4-6","#,
                                                       with: #""model":"anthropic/claude-sonnet-4-6","session_id":"00000000-0000-0000-0000-000000000001","#))
    }

    /// A photo turn marks its last part. A turn with no text (an assistant turn that only called tools, an empty message)
    /// is left as it is: Anthropic refuses `cache_control` on an empty text block.
    @Test func theLastPartOfAPhotoTurnIsMarkedAndAnEmptyTurnIsLeftAlone() throws {
        let content: [[String: Any]] = [["type": "text", "text": "What is this?"], ["type": "image_url", "image_url": ["url": "data:x"]]]
        let photo: [String: Any] = ["role": "user", "content": content]
        let parts = try #require(AnyRouterEngine.markingBreakpoints([photo]).last?["content"] as? [[String: Any]])
        #expect(parts[0]["cache_control"] == nil)
        #expect(parts[1]["cache_control"] as? [String: String] == ["type": "ephemeral"])

        let calls = AnyRouterEngine.assistantMessage(text: "", calls: [ToolCall(id: "c", name: "calculator", argumentsJSON: "{}")])
        #expect(AnyRouterEngine.markingBreakpoints([calls]).last?["content"] is NSNull)
        #expect(AnyRouterEngine.markingBreakpoints([["role": "user", "content": ""]]).last?["content"] as? String == "")
    }
}
