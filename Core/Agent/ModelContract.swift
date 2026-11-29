import Foundation

/// What a model reads: the system text, then the messages (agent v2 K1c).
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
    /// Old tool results cleared to fit the window.
    case clearedResults
    /// The chat before the question folded into one summary.
    case compaction
}

/// One round asked of a model (agent v2 K2a). The run's earlier rounds are at the end of the prompt, each a reply sent
/// with its run. The model proposes calls; the `Agent` runs them.
struct ModelRequest: Sendable {
    var prompt: ModelPrompt
    var tools: [ToolSpec] = []
    var toolChoice = ToolChoice.auto
    var settings = GenerationParams()
    /// Runs the calls of a model that keeps its framework's own tool loop (`ModelTraits.runsTools`); nil for the rest.
    var executor: (any ToolHost)? = nil
    /// The chat this round belongs to, nil outside a chat (a title, a summary, a compaction, a Shortcut). The AnyRouter
    /// engine sends it as `session_id`, so the router keeps the chat on the upstream whose prompt cache is warm (agent v2
    /// U16). A local MLX model keeps a session per id between turns (U14); a nil id always starts fresh. The chat's
    /// `CloudCacheMiddleware` sets it on every request, local models included.
    var sessionID: UUID? = nil
    /// Mark the system text and the last message as prompt-cache breakpoints (Anthropic's `cache_control`, U16).
    var cacheBreakpoints = false
    /// Set when this round's request starts over on purpose; nil when it repeats the last one and adds to it.
    var contextBreak: ContextBreak? = nil
}

/// What the `Agent` needs to know of a model.
struct ModelTraits: Sendable {
    /// The run's room for tool results; nil when the window is unknown and nothing is cut or cleared.
    var budget: ContextBudget? = nil
    /// Most tool rounds of one reply. The round after the last has tools off.
    var maxToolRounds = 0
    /// The model runs its framework's own tool loop (Apple's): the Agent hands it the executor, asks once and passes on
    /// what it streams.
    var runsTools = false
    /// The model can run a subagent, itself on a loop of its own (PLAN D28 S1).
    var runsSubagents = false
}

/// A source of models: it lists them, and makes the one a reply runs on.
protocol ModelProvider: Sendable {
    var source: ModelSource { get }
    func availableModels() async throws -> [ModelDescriptor]
    func model(for descriptor: ModelDescriptor) -> any ChatModel
}

/// One model of a provider. The value is cheap and made for each reply: what outlives a reply (loaded weights, a kept
/// context) lives with the engine, in `LocalResidency`. `stream` runs one round: text and reasoning as they come, a
/// `.toolCall` for each call it proposes, then usage, metadata and `.finish`. Dropping the consumer Task must stop
/// generation; implementations use `continuation.onTermination`.
protocol ChatModel: Sendable {
    var descriptor: ModelDescriptor { get }
    var traits: ModelTraits { get }
    /// Tokens `request` would hold, as the model reads it. Asked only when `traits.budget` is set.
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
}
