import Foundation

struct ModelPrompt: Hashable, Sendable {
    var system: String? = nil
    var messages: [ModelMessage]
}

/// Whether a round may call tools. With `none` the tools stay listed, so the history that mentions them still reads.
enum ToolChoice: Sendable {
    case auto, none
}

/// Why a round's request does not repeat the one before it, on purpose (agent v2 U20). Every prompt cache reads only as
/// far as a request repeats the last one; these breaks are planned and named.
enum ContextBreak: String, Sendable {
    case clearedResults
    case compaction
}

struct ModelRequest: Sendable {
    var prompt: ModelPrompt
    var tools: [ToolSpec] = []
    var toolChoice = ToolChoice.auto
    var settings = GenerationParams()
    var executor: (any ToolHost)? = nil
    /// The chat this round belongs to, nil outside a chat (a title, a summary, a compaction, a Shortcut). The AnyRouter
    /// engine sends it as `session_id`, so the router keeps the chat on the upstream whose prompt cache is warm (agent v2
    /// U16). A local MLX model keeps a session per id between turns (U14); a nil id always starts fresh. The chat's
    /// `CloudCacheMiddleware` sets it on every request, local models included.
    var sessionID: UUID? = nil
    /// Mark the system text and the last message as prompt-cache breakpoints (Anthropic's `cache_control`, U16).
    var cacheBreakpoints = false
    var contextBreak: ContextBreak? = nil
}

struct ModelTraits: Sendable {
    var budget: ContextBudget? = nil
    var maxToolRounds = 0
    var runsTools = false
    var runsSubagents = false
}

protocol ModelProvider: Sendable {
    var source: ModelSource { get }
    func availableModels() async throws -> [ModelDescriptor]
    /// Every model it lists, by kind. An engine whose one answer holds more than chat models gives them all here.
    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]]
    func model(for descriptor: ModelDescriptor) -> any ChatModel
}

extension ModelProvider {
    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] { [.chat: try await availableModels()] }
}

/// One model of a provider. The value is cheap and made for each reply: what outlives a reply (loaded weights, a kept
/// context) lives with the engine, in `LocalResidency`. `stream` runs one round: text and reasoning as they come, a
/// `.toolCall` for each call it proposes, then usage, metadata and `.finish`. Dropping the consumer Task must stop
/// generation; implementations use `continuation.onTermination`.
protocol ChatModel: Sendable {
    var descriptor: ModelDescriptor { get }
    var traits: ModelTraits { get }
    func countTokens(_ request: ModelRequest) -> Int
    /// Gets the model ready for the next turn of `chat` while the person is still typing (the composer got focus). Only
    /// Apple's on-device model does anything (agent v2 U15). It never throws, returns at once, and is cheap to repeat.
    func prewarm(chat: UUID) async
    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error>
}

extension ChatModel {
    var traits: ModelTraits { ModelTraits() }
    func countTokens(_ request: ModelRequest) -> Int { 0 }
    func prewarm(chat: UUID) async {}

    /// Runs one round and joins its text parts; reasoning, usage and the rest are dropped. A stream error is thrown.
    func text(for request: ModelRequest) async throws -> String {
        var text = ""
        for try await part in stream(request) {
            if case .text(let piece) = part { text += piece }
        }
        return text
    }
}
