import Foundation
import MLXLLM
import MLXLMCommon

/// Chats with downloaded MLX models through mlx-swift-lm. Needs a real GPU: unavailable in the Simulator.
final class MLXEngine: ModelProvider {
    let source: ModelSource = .mlx

    fileprivate let storage: LocalModelStorage
    private let catalog: CatalogService
    fileprivate let residency: LocalResidency
    /// The person's switch for tools on this engine's models: with it on, a model whose family has a tool format lists
    /// `.tools` and writes and reads the tool text itself.
    fileprivate let isToolsEnabled: @Sendable () -> Bool
    fileprivate let makeID: @Sendable () -> String

    /// Pass one `LocalResidency` to every local engine of the app. Without it the engine keeps its own.
    init(storage: LocalModelStorage = LocalModelStorage(), catalog: CatalogService = CatalogService(),
         telemetry: any Telemetry = NoopTelemetry(), residency: LocalResidency? = nil,
         isToolsEnabled: @escaping @Sendable () -> Bool = { false }, makeID: @escaping @Sendable () -> String = { UUID().uuidString }) {
        self.isToolsEnabled = isToolsEnabled
        self.makeID = makeID
        self.storage = storage
        self.catalog = catalog
        self.residency = residency ?? LocalResidency(telemetry: telemetry)
    }

    static var availability: MLXAvailability {
        #if targetEnvironment(simulator)
        return .unavailable("MLX models need an iPhone or iPad with a GPU. Use a GGUF model in the Simulator.")
        #else
        return .available
        #endif
    }

    func availableModels() async throws -> [ModelDescriptor] {
        let entries = (try? await catalog.entries()) ?? []
        return LocalToolText.listed(LocalModelDescriptors.installed(format: .mlx, storage: storage, catalog: entries), enabled: isToolsEnabled())
    }

    /// Frees the loaded weights, e.g. on a memory warning.
    func unload() async {
        await residency.models.unload()
    }

    /// Id of the model whose weights are in memory now.
    func loadedModelID() async -> String? {
        await residency.models.loadedID
    }

    /// Frees the weights when they belong to `modelID`, for example because it was deleted.
    func unload(modelID: String) async {
        await residency.models.unload(ifID: modelID)
    }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        MLXChatModel(engine: self, descriptor: descriptor)
    }

    fileprivate static func generate(
        _ container: ModelContainer, conversation: MLXConversation, params: GenerationParams, kvSize: Int,
        into continuation: AsyncThrowingStream<ModelPart, Error>.Continuation
    ) async throws {
        let parameters = GenerateParameters(
            // The rolling KV cache is the chat's window (agent v2 U4): older tokens never rotate out before a compaction.
            maxTokens: params.maxTokens, maxKVSize: kvSize,
            temperature: Float(params.temperature), topP: Float(params.topP))
        let history = conversation.history.map { turn in
            Chat.Message(role: turn.role == "assistant" ? .assistant : .user, content: turn.content)
        }
        let session = ChatSession(
            container, instructions: conversation.instructions, history: history, generateParameters: parameters)

        var usage: (prompt: Int, completion: Int)?
        var finishReason = "stop"
        for try await generation in session.streamDetails(to: conversation.prompt) {
            switch generation {
            case .chunk(let text):
                continuation.yield(.text(text))
            case .info(let info):
                usage = (info.promptTokenCount, info.generationTokenCount)
                if case .length = info.stopReason { finishReason = "length" }
            default:
                break // reasoning, tool calls and steering are not part of v1 chat
            }
        }
        // The consumer left: the stream above ended early, so do not report a normal finish.
        if Task.isCancelled { throw CancellationError() }
        if let usage {
            // A new ChatSession per reply runs the whole prompt, so all of it is decoded (agent v2 U1; U14 keeps one).
            continuation.yield(.usage(Usage(input: usage.prompt, output: usage.completion, decoded: usage.prompt)))
        }
        continuation.yield(.finish(reason: finishReason))
    }
}

/// One downloaded MLX model. Its loaded weights live in the engine's `LocalResidency`, shared by every reply, so this value
/// is made for each reply.
struct MLXChatModel: ChatModel {
    let engine: MLXEngine
    let descriptor: ModelDescriptor

    private var toolText: LocalToolText { LocalToolText(descriptor: descriptor, isEnabled: engine.isToolsEnabled, makeID: engine.makeID) }

    var traits: ModelTraits { toolText.traits }

    func countTokens(_ request: ModelRequest) -> Int { toolText.countTokens(request) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let (storage, residency, model) = (engine.storage, engine.residency, descriptor)
        return toolText.stream(request) { sent in
            let (prompt, params) = (sent.prompt, sent.settings)
            return AsyncThrowingStream { continuation in
                let task = Task.detached(priority: .userInitiated) {
                    await residency.gate.acquire()
                    do {
                        // Stop pressed while this waited its turn: do not load a model for a reply nobody reads.
                        try Task.checkCancellation()
                        if case .unavailable(let reason) = MLXEngine.availability { throw MLXError.unavailable(reason) }
                        guard storage.isInstalled(entryID: model.id) else { throw MLXError.modelNotInstalled(model.id) }
                        let conversation = try MLXConversation.split(messages: prompt.messages, systemPrompt: prompt.system)
                        let directory = storage.directory(forEntryID: model.id)
                        let container = try await residency.models.weights(
                            ModelContainer.self, at: directory.path, id: model.id,
                            installedAt: storage.readManifest(entryID: model.id)?.completedAt, source: .mlx
                        ) { try await loadModelContainer(from: directory, using: TransformersTokenizerLoader()) }
                        try await MLXEngine.generate(
                            container, conversation: conversation, params: params, kvSize: CompactionLogic.mlxKVSize(for: model),
                            into: continuation)
                        continuation.finish()
                    } catch is CancellationError {
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                    await residency.gate.release()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }
}
