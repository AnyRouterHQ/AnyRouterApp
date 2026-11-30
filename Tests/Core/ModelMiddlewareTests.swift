import Foundation
import Testing
@testable import AnyRouter

/// Gives each request a session, and breakpoints when the model it is in front of is a cloud model.
private struct MarksCloudRequests: ModelMiddleware {
    let session: UUID
    func prepare(_ request: ModelRequest, for model: ModelDescriptor) -> ModelRequest {
        var next = request
        next.sessionID = session
        next.cacheBreakpoints = model.source == .anyrouter
        return next
    }
}

private final class SeenRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [ModelRequest] = []
    var all: [ModelRequest] { lock.withLock { raw } }
    func add(_ request: ModelRequest) { lock.withLock { raw.append(request) } }
}

/// A cloud model on the app's loop that counts ten tokens a message and records what it is asked.
private struct RecordingModel: ChatModel {
    let descriptor = testModel(id: "anyrouter/anthropic/claude", source: .anyrouter)
    let traits = ModelTraits(maxToolRounds: 7, runsSubagents: true)
    let seen: SeenRequests

    func countTokens(_ request: ModelRequest) -> Int { request.prompt.messages.count * 10 }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        seen.add(request)
        return AsyncThrowingStream { continuation in
            continuation.yield(.text("hi"))
            continuation.finish()
        }
    }
}

private final class PrewarmedChats: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [UUID] = []
    var chats: [UUID] { lock.withLock { raw } }
    func add(_ chat: UUID) { lock.withLock { raw.append(chat) } }
}

private struct CountingPrewarm: ChatModel {
    let descriptor = testModel()
    let log = PrewarmedChats()

    func prewarm(chat: UUID) async { log.add(chat) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

struct ModelMiddlewareTests {
    private let request = ModelRequest(prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "hi")]))

    /// The Agent reads a model's traits and token counts. A wrapper that fell back to the defaults would give a cloud
    /// model no tool rounds and no budget.
    @Test func aWrappedModelReadsAsTheModelItWraps() {
        let base = RecordingModel(seen: SeenRequests())
        let wrapped = base.using(MarksCloudRequests(session: UUID()))
        #expect(wrapped.descriptor == base.descriptor)
        #expect(wrapped.traits.maxToolRounds == 7)
        #expect(wrapped.traits.runsSubagents)
        #expect(wrapped.countTokens(request) == 10)
    }

    /// A model with nothing to warm does nothing, and a wrapper passes a prewarm on to the model it wraps.
    @Test func aPrewarmReachesTheWrappedModel() async {
        let base = RecordingModel(seen: SeenRequests())
        await base.prewarm(chat: UUID())
        let counting = CountingPrewarm()
        let wrapped = counting.using(MarksCloudRequests(session: UUID()))
        let chat = UUID()
        await wrapped.prewarm(chat: chat)
        #expect(counting.log.chats == [chat])
    }

    @Test func eachRequestGoesThroughTheMiddlewareAndTheCallersRequestStaysAsItWas() async throws {
        let seen = SeenRequests()
        let session = UUID()
        let wrapped = RecordingModel(seen: seen).using(MarksCloudRequests(session: session))
        var parts: [ModelPart] = []
        for try await part in wrapped.stream(request) { parts.append(part) }
        #expect(parts == [.text("hi")])
        #expect(seen.all.map(\.sessionID) == [session])
        #expect(seen.all.map(\.cacheBreakpoints) == [true], "the middleware is told which model it is in front of")
        #expect(request.sessionID == nil && !request.cacheBreakpoints)
    }
}
