import Foundation

/// What a model reads: the system text, then the messages (agent v2 K1c).
struct ModelPrompt: Hashable, Sendable {
    var system: String? = nil
    var messages: [ModelMessage]
}

/// One reply asked of a model. With `tools` the model may call them, and until K2 it runs the app's tool loop itself.
/// With `resume` a model on that loop goes on from a run that stopped (agent design 1.3).
struct ModelRequest: Sendable {
    var prompt: ModelPrompt
    var tools: (any ToolHost)? = nil
    var settings = GenerationParams()
    var resume: AgentResume? = nil
}

/// A source of models: it lists them, and makes the one a reply runs on.
protocol ModelProvider: Sendable {
    var source: ModelSource { get }
    func availableModels() async throws -> [ModelDescriptor]
    func model(for descriptor: ModelDescriptor) -> any ChatModel
}

/// One model of a provider. The value is cheap and made for each reply: what outlives a reply (loaded weights, a kept
/// context) lives with the engine, in `LocalResidency`. Dropping the consumer Task must stop generation; implementations
/// use `continuation.onTermination`.
protocol ChatModel: Sendable {
    var descriptor: ModelDescriptor { get }
    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error>
}

/// A model on the app's tool loop, which can go on from a saved run (`ModelRequest.resume`). Apple's models run their
/// framework's loop instead, so a stopped run of theirs goes on as a new turn (`AgentLoop.continuing`). K2 deletes it.
protocol ResumableModel: ChatModel {}
