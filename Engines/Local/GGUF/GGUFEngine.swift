import Foundation
import Synchronization

final class GGUFEngine: ModelProvider {
    let source: ModelSource = .gguf

    fileprivate let storage: LocalModelStorage
    fileprivate let catalog: CatalogService
    fileprivate let residency: LocalResidency
    fileprivate let attachments: AttachmentStore
    /// Where each load leaves its steps (Settings › Diagnostics). Nil records nothing.
    fileprivate let loadLog: DiagnosticsStore?
    /// A load the warm-up started, by model id: the first reply after it adds its steps to the same record.
    fileprivate let warmedTraces = Mutex<[String: ModelLoadRecorder]>([:])
    fileprivate let photos = PhotoScaler()
    /// The person's switch for tools on this engine's models: with it on, a model whose family has a tool format lists
    /// `.tools` and writes and reads the tool text itself.
    fileprivate let isToolsEnabled: @Sendable () -> Bool
    fileprivate let makeID: @Sendable () -> String
    /// One generation at a time, shared with the other local engines. Internal so tests can hold it.
    var gate: GenerationGate { residency.gate }

    /// Pass one `LocalResidency` to every local engine of the app. Without it the engine keeps its own.
    init(storage: LocalModelStorage = LocalModelStorage(), catalog: CatalogService = CatalogService(),
         telemetry: any Telemetry = NoopTelemetry(), residency: LocalResidency? = nil,
         attachments: AttachmentStore = .shared, loadLog: DiagnosticsStore? = nil,
         isToolsEnabled: @escaping @Sendable () -> Bool = { false }, makeID: @escaping @Sendable () -> String = { UUID().uuidString }) {
        self.isToolsEnabled = isToolsEnabled
        self.makeID = makeID
        self.storage = storage
        self.attachments = attachments
        self.loadLog = loadLog
        self.catalog = catalog
        self.residency = residency ?? LocalResidency(telemetry: telemetry)
    }

    func availableModels() async throws -> [ModelDescriptor] {
        let entries = (try? await catalog.entries()) ?? []
        return LocalToolText.listed(LocalModelDescriptors.installed(format: .gguf, storage: storage, catalog: entries), enabled: isToolsEnabled())
    }

    /// Frees the loaded weights, e.g. on a memory warning.
    func unload() async {
        await residency.models.unload()
    }

    func loadedModelID() async -> String? {
        await residency.models.loadedID
    }

    /// Frees the weights when they belong to `modelID`, for example because it was deleted.
    func unload(modelID: String) async {
        await residency.models.unload(ifID: modelID)
    }

    /// For the smoke report: which formatter writes this model's prompt, what it writes for "hi", and which of the given
    /// special tokens stop generation. Loads the model if it is not loaded. Nil when the model is not installed.
    func promptReport(model: ModelDescriptor, stopTexts: [String]) async -> (path: String, prompt: String, stops: String)? {
        guard let manifest = storage.readManifest(entryID: model.id), let file = manifest.files.first,
              let llama = try? await loadWeights(model.id, file: file.path, installedAt: manifest.completedAt)
        else { return nil }
        let formatted = llama.format([PromptMessage(role: "user", content: "hi")], thinking: false)
        return (formatted.path.rawValue, formatted.text, llama.stopReport(for: stopTexts))
    }

    /// For the smoke report: how llama.cpp keeps this model's memory. Loads the model if it is not loaded.
    func cacheKind(model: ModelDescriptor) async -> LlamaModel.CacheKind? {
        guard let manifest = storage.readManifest(entryID: model.id), let file = manifest.files.first,
              let llama = try? await loadWeights(model.id, file: file.path, installedAt: manifest.completedAt)
        else { return nil }
        return llama.cacheKind
    }

    /// For the smoke report: from now on each reply of this model records what it reused of the kept context. Loads the
    /// model if it is not loaded. A new load records nothing.
    func recordReuse(model: ModelDescriptor) async {
        guard let manifest = storage.readManifest(entryID: model.id), let file = manifest.files.first,
              let llama = try? await loadWeights(model.id, file: file.path, installedAt: manifest.completedAt)
        else { return }
        llama.recordsReuse = true
    }

    /// For the smoke report: what the last recorded reply reused of the kept context (`LlamaModel.reuseReport`). Nil when
    /// no reply of the loaded weights was recorded.
    func reuseReport(model: ModelDescriptor, withText: Bool) async -> String? {
        guard let manifest = storage.readManifest(entryID: model.id), let file = manifest.files.first,
              let llama = try? await loadWeights(model.id, file: file.path, installedAt: manifest.completedAt)
        else { return nil }
        return llama.reuseReport(withText: withText)
    }

    /// Loads the weights ahead of the first message. No context is created, so it costs memory but no compute.
    /// Does nothing for a model that is not installed, and nothing while a generation is running: a warm-up never
    /// competes with a chat. A send that arrives during the warm-up waits at the gate, then finds the weights loaded.
    func warm(model: ModelDescriptor) async {
        guard let manifest = storage.readManifest(entryID: model.id), let file = manifest.files.first else { return }
        guard await residency.gate.tryAcquire() else { return }
        let trace = loadLog.map { ModelLoadRecorder(store: $0, model: file.path) }
        _ = try? await loadWeights(model.id, file: file.path, installedAt: manifest.completedAt, trace: trace)
        if let trace, trace.isOpen { warmedTraces.withLock { $0[model.id] = trace } }
        await residency.gate.release()
    }

    fileprivate func loadWeights(
        _ id: String, file: String, installedAt: Date?, trace: ModelLoadRecorder? = nil
    ) async throws -> LlamaModel {
        let path = storage.fileURL(forEntryID: id, path: file).path
        return try await residency.models.weights(
            LlamaModel.self, at: path, id: id, installedAt: installedAt, source: .gguf
        ) {
            trace?.mark(.started)
            do {
                let llama = try LlamaModel(path: path)
                trace?.mark(.mapped, note: llama.loadPlan)
                return llama
            } catch {
                trace?.mark(.failed, note: error.localizedDescription)
                throw error
            }
        }
    }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        LlamaChatModel(engine: self, descriptor: descriptor)
    }

    /// What a message with photos needs from the model's files: the projector, and the image size it reads.
    struct ImageInput: Equatable, Sendable {
        var projectorPath: String
        var side: Int
    }

    /// Set when this request's photo message (`VisionInput.imageMessageIndex`) has photos and a projector is on disk, in
    /// the download or as the photo add-on. Otherwise the photos go in as the text read from them.
    fileprivate func imageInput(model: ModelDescriptor, messages: [ModelMessage], from id: UUID?) async -> ImageInput? {
        guard Self.hasImages(messages, from: id) else { return nil }
        let entry = (try? await catalog.entries())?.first { $0.id == model.id }
        guard let projector = storage.projectorURL(forEntryID: model.id, addOn: entry?.photoAddOn) else { return nil }
        return ImageInput(projectorPath: projector.path, side: VisionInput.imageSide(for: entry?.vision))
    }

    static func hasImages(_ messages: [ModelMessage], from id: UUID? = nil) -> Bool {
        VisionInput.imageMessageIndex(in: messages, from: id) != nil
    }

    fileprivate static func runWithImages(
        _ llama: LlamaModel, prompt: ModelPrompt, params: GenerationParams, sampling: CatalogSampling?, input: ImageInput,
        photos: PhotoScaler, store: AttachmentStore, trace: ModelLoadRecorder?, emit: (String) -> Void
    ) throws -> LlamaResult {
        let contextSize = llama.contextSize
        let contextCap = try llama.imageContextCap(projectorPath: input.projectorPath)
        let reserve = min(params.maxTokens ?? 1024, contextSize / 2)
        let built = VisionInput.prompt(from: prompt.messages, systemPrompt: prompt.system, imagesFrom: params.imagesFrom)
        let photoTokens = built.images.count * VisionInput.tokensPerImage
        // The photo context can be smaller than the planned one, so trim to what generate will really have.
        let budget = min(contextSize, contextCap ?? contextSize) - reserve
        let fitted = try PromptBuilder.trimmed(built.messages) {
            try llama.tokenize(llama.formatPrompt($0, thinking: params.thinking)).count + photoTokens <= budget
        }
        guard let fitted else {
            let needed = try llama.tokenize(llama.formatPrompt(built.messages, thinking: params.thinking)).count + photoTokens
            throw GGUFError.promptTooLong(tokens: needed, limit: budget)
        }
        let scaled = try photos.photos(built.images, side: input.side, store: store)
        let text = llama.formatPrompt(fitted, thinking: params.thinking)
        let prepared = try llama.prepareImages(
            text: text, images: scaled, projectorPath: input.projectorPath, contextCap: contextCap)
        if let opened = PromptBuilder.openedReasoning(in: text) { emit(opened) }
        return try llama.generate(
            images: prepared, params: params, sampling: sampling, isCancelled: { Task.isCancelled },
            onStep: trace?.onStep, emit: emit)
    }

    fileprivate static func run(
        _ llama: LlamaModel, prompt: ModelPrompt, params: GenerationParams, sampling: CatalogSampling?,
        trace: ModelLoadRecorder?, emit: (String) -> Void
    ) throws -> LlamaResult {
        let contextSize = llama.contextSize
        let reserve = min(params.maxTokens ?? 1024, contextSize / 2)
        let budget = contextSize - reserve
        let all = PromptBuilder.promptMessages(from: prompt.messages, systemPrompt: prompt.system)
        let fitted = try PromptBuilder.trimmed(all) {
            try llama.tokenize(llama.formatPrompt($0, thinking: params.thinking)).count <= budget
        }
        guard let fitted else {
            let needed = try llama.tokenize(llama.formatPrompt(all, thinking: params.thinking)).count
            throw GGUFError.promptTooLong(tokens: needed, limit: budget)
        }
        let text = llama.formatPrompt(fitted, thinking: params.thinking)
        let tokens = try llama.tokenize(text)
        if let opened = PromptBuilder.openedReasoning(in: text) { emit(opened) }
        return try llama.generate(
            promptTokens: tokens, params: params, sampling: sampling, isCancelled: { Task.isCancelled },
            onStep: trace?.onStep, emit: emit)
    }
}

/// One downloaded GGUF model, run by llama.cpp. Its loaded weights live in the engine's `LocalResidency`, shared by every
/// reply, so this value is made for each reply.
struct LlamaChatModel: ChatModel {
    let engine: GGUFEngine
    let descriptor: ModelDescriptor

    private var toolText: LocalToolText { LocalToolText(descriptor: descriptor, isEnabled: engine.isToolsEnabled, makeID: engine.makeID) }

    var traits: ModelTraits { toolText.traits }

    func countTokens(_ request: ModelRequest) -> Int { toolText.countTokens(request) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let (engine, model) = (self.engine, descriptor)
        let (storage, residency) = (engine.storage, engine.residency)
        return toolText.stream(request) { sent in
            let (prompt, params) = (sent.prompt, sent.settings)
            return AsyncThrowingStream { continuation in
                let task = Task.detached(priority: .userInitiated) {
                    await residency.gate.acquire()
                    // Steps of this reply are recorded only when it loaded the weights, or follows the warm-up that did.
                    var steps: ModelLoadRecorder?
                    do {
                        // Stop pressed while this waited its turn: do not load a model for a reply nobody reads.
                        try Task.checkCancellation()
                        guard let manifest = storage.readManifest(entryID: model.id), let file = manifest.files.first else {
                            throw GGUFError.modelNotInstalled(model.id)
                        }
                        let warmed = engine.warmedTraces.withLock { $0.removeValue(forKey: model.id) }
                        let trace = warmed ?? engine.loadLog.map { ModelLoadRecorder(store: $0, model: file.path) }
                        let llama = try await engine.loadWeights(model.id, file: file.path, installedAt: manifest.completedAt, trace: trace)
                        steps = trace?.isOpen == true ? trace : nil
                        let sampling = (try? await engine.catalog.entries())?.first(where: { $0.id == model.id })?.sampling
                        let tuned = sampling.map { $0.applied(to: params) } ?? params
                        let result: LlamaResult
                        if let images = await engine.imageInput(model: model, messages: prompt.messages, from: params.imagesFrom) {
                            result = try GGUFEngine.runWithImages(
                                llama, prompt: prompt, params: tuned, sampling: sampling, input: images, photos: engine.photos, store: engine.attachments,
                                trace: steps
                            ) { continuation.yield(.text($0)) }
                        } else {
                            result = try GGUFEngine.run(llama, prompt: prompt, params: tuned, sampling: sampling, trace: steps) {
                                continuation.yield(.text($0))
                            }
                        }
                        continuation.yield(
                            .usage(Usage(input: result.promptTokens, output: result.completionTokens, decoded: result.decodedTokens)))
                        continuation.yield(.finish(reason: result.finishReason))
                        continuation.finish()
                    } catch is CancellationError {
                        steps?.mark(.stopped)
                        continuation.finish()
                    } catch {
                        if steps?.isOpen == true { steps?.mark(.failed, note: error.localizedDescription) }
                        continuation.finish(throwing: error)
                    }
                    await residency.gate.release()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }
}
