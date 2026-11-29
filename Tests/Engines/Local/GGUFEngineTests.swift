import Foundation
import Testing
@testable import AnyRouter

struct LocalModelDescriptorsTests {
    private func install(_ entry: CatalogEntry, in storage: LocalModelStorage, path: String, bytes: String = "data") throws {
        let url = storage.partialFileURL(forEntryID: entry.id, path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes.utf8).write(to: url)
        try ModelInstaller.verifyAndInstall(
            DownloadJobRecord(entry: entry, files: [HFFile(path: path, size: Int64(bytes.utf8.count))]), storage: storage)
    }

    @Test func listsOnlyInstalledModelsOfTheAskedFormat() throws {
        let storage = LocalModelStorage(root: makeTempDirectory())
        let gguf = sampleGGUF(repo: "org/a-GGUF", file: "a-Q4_K_M.gguf", title: "Alpha")
        let mlx = sampleMLX(repo: "org/b-4bit", title: "Beta")
        try install(gguf, in: storage, path: "a-Q4_K_M.gguf")
        try install(mlx, in: storage, path: "model.safetensors")

        let result = LocalModelDescriptors.installed(format: .gguf, storage: storage, catalog: [gguf, mlx])
        #expect(result.map(\.id) == [gguf.id])
        #expect(result.first?.source == .gguf)
        #expect(result.first?.isInstalled == true)
        #expect(result.first?.displayName == "Alpha")
        #expect(result.first?.sizeBytes == 4, "size is what is on disk")
    }

    /// Agent v2 U4: an MLX model's compaction window and its KV cache are one number, the planned context, so the cache
    /// never rotates the oldest tokens (the system prompt first) out before the chat compacts.
    @Test func anMLXModelsWindowIsItsKVCacheSize() throws {
        let storage = LocalModelStorage(root: makeTempDirectory())
        let entry = CatalogEntry(
            repo: "org/Planned-4bit", format: .mlx, title: "Planned", sizeBytes: 2_000_000_000, contextLength: 131_072,
            memory: CatalogMemory(fullKVBytesPerToken: 114_688))
        try install(entry, in: storage, path: "model.safetensors")
        let roomy = DeviceMemory(budgetBytes: 6_000_000_000, physicalBytes: 8_000_000_000)
        let tight = DeviceMemory(budgetBytes: 3_400_000_000, physicalBytes: 6_000_000_000)
        for memory in [roomy, tight] {
            let model = try #require(LocalModelDescriptors.installed(format: .mlx, storage: storage, catalog: [entry], memory: memory).first)
            let planned = FitPlanner.estimate(try #require(entry.memoryProfile), memory: memory).context
            #expect(model.contextLength == planned)
            #expect(CompactionLogic.window(for: model) == CompactionLogic.mlxKVSize(for: model))
            #expect(CompactionLogic.mlxKVSize(for: model) == planned)
        }
        let unknown = ModelDescriptor(id: "mlx/x", source: .mlx, displayName: "x", contextLength: nil, capabilities: [.chat],
                                      sizeBytes: nil, isInstalled: true)
        #expect(CompactionLogic.mlxKVSize(for: unknown) == 4096)
    }

    @Test func aModelUnknownToTheCatalogIsNamedAfterItsRepo() throws {
        let storage = LocalModelStorage(root: makeTempDirectory())
        let entry = sampleMLX(repo: "someone/Custom-4bit")
        try install(entry, in: storage, path: "model.safetensors")
        let result = LocalModelDescriptors.installed(format: .mlx, storage: storage, catalog: [])
        #expect(result.first?.displayName == "Custom-4bit")
        #expect(result.first?.source == .mlx)
    }

    @Test func ggufNamesCarryTheQuantization() {
        var entry = sampleGGUF(title: "Qwen3 1.7B")
        entry.quantization = "Q4_K_M"
        #expect(entry.descriptor(isInstalled: false).displayName == "Qwen3 1.7B (Q4_K_M)")
        #expect(entry.descriptor(isInstalled: false).id == entry.id)
    }
}

struct GGUFEngineTests {
    private let entry = tinyLlamaEntry()

    private func makeEngine(installFixture: Bool, loadLog: DiagnosticsStore? = nil) throws -> GGUFEngine {
        let storage = LocalModelStorage(root: makeTempDirectory())
        if installFixture { try installTinyLlama(in: storage) }
        return GGUFEngine(storage: storage, catalog: emptyCatalogService(), loadLog: loadLog)
    }

    private func collect(_ engine: GGUFEngine, prompt: String, params: GenerationParams) async throws -> [ModelPart] {
        let model = entry.descriptor(isInstalled: true)
        var deltas: [ModelPart] = []
        for try await delta in engine.model(for: model).stream(ModelRequest(prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: prompt)]), settings: params)) {
            deltas.append(delta)
        }
        return deltas
    }

    private func text(_ deltas: [ModelPart]) -> String {
        deltas.compactMap { delta -> String? in
            if case .text(let piece) = delta { return piece }
            return nil
        }.joined()
    }

    /// A phone test of a big model needs evidence even when the system ends the app: each load leaves one record with
    /// its steps, and a reply on weights already loaded adds none.
    @Test(.timeLimit(.minutes(2)))
    func aLoadAndItsFirstReplyLeaveOneRecordOfTheirSteps() async throws {
        let store = DiagnosticsStore(directory: makeTempDirectory().appending(path: "Diagnostics"))
        let engine = try makeEngine(installFixture: true, loadLog: store)
        var params = GenerationParams()
        params.temperature = 0
        params.maxTokens = 8
        _ = try await collect(engine, prompt: "Once upon a time", params: params)
        _ = try await collect(engine, prompt: "Once upon a time", params: params)
        let records = store.list()
        #expect(records.map(\.kind) == [.modelLoad])
        let trace = try #require(records.first.flatMap(store.modelLoadTrace(of:)))
        #expect(trace.model == "stories260K.gguf", "the record names the file, never the repo")
        #expect(trace.stages.map(\.step) == [.started, .mapped, .contextReady, .firstToken, .finished])
        #expect(trace.stages[1].note?.contains("token context") == true)
    }

    @Test(.timeLimit(.minutes(2)))
    func theFirstReplyAfterAWarmUpAddsToTheWarmUpsRecord() async throws {
        let store = DiagnosticsStore(directory: makeTempDirectory().appending(path: "Diagnostics"))
        let engine = try makeEngine(installFixture: true, loadLog: store)
        await engine.warm(model: entry.descriptor(isInstalled: true))
        var params = GenerationParams()
        params.temperature = 0
        params.maxTokens = 4
        _ = try await collect(engine, prompt: "Hi", params: params)
        let records = store.list()
        #expect(records.count == 1)
        let trace = try #require(records.first.flatMap(store.modelLoadTrace(of:)))
        #expect(trace.stages.map(\.step) == [.started, .mapped, .contextReady, .firstToken, .finished])
    }

    @Test func engineListsTheInstalledGGUFModel() async throws {
        let engine = try makeEngine(installFixture: true)
        let models = try await engine.availableModels()
        #expect(models.map(\.id) == [entry.id])
        #expect(engine.source == .gguf)
    }

    @Test func streamingAModelThatIsNotDownloadedFailsWithAClearError() async throws {
        let engine = try makeEngine(installFixture: false)
        await #expect(throws: GGUFError.modelNotInstalled(entry.id)) {
            _ = try await collect(engine, prompt: "hi", params: GenerationParams())
        }
    }

    @Test(.timeLimit(.minutes(2)))
    func realLlamaCppRunStreamsTextThenUsageThenDone() async throws {
        let engine = try makeEngine(installFixture: true)
        var params = GenerationParams()
        params.temperature = 0
        params.maxTokens = 12
        let deltas = try await collect(engine, prompt: "Once upon a time", params: params)

        guard case .finish(let reason)? = deltas.last else {
            Issue.record("stream must end with .finish, got \(deltas)")
            return
        }
        #expect(reason == "length" || reason == "stop")
        let usage = deltas.compactMap { delta -> (Int, Int)? in
            if case .usage(let usage) = delta { return (usage.input, usage.output) } else { return nil }
        }
        #expect(usage.count == 1)
        #expect((usage.first?.0 ?? 0) > 0, "prompt tokens are counted")
        #expect((usage.first?.1 ?? 0) <= 12, "maxTokens is respected")
        #expect(!text(deltas).isEmpty || reason == "stop")
    }

    /// Agent v2 U11: the next turn reads only what the kept context does not hold, and answers as a cold context does.
    /// After an unload, which the memory warning and the background unload call, the whole prompt is read again.
    @Test(.timeLimit(.minutes(2)))
    func aKeptContextReadsOnlyTheNewTurnAndAnswersAsAColdOne() async throws {
        let engine = try makeEngine(installFixture: true)
        var params = GenerationParams()
        params.temperature = 0
        params.maxTokens = 8
        func turn(_ messages: [ModelMessage]) async throws -> (text: String, usage: Usage) {
            let request = ModelRequest(prompt: ModelPrompt(system: "Tell a short story.", messages: messages), settings: params)
            var parts: [ModelPart] = []
            for try await part in engine.model(for: entry.descriptor(isInstalled: true)).stream(request) { parts.append(part) }
            let usage = try #require(parts.lazy.compactMap { part -> Usage? in
                if case .usage(let usage) = part { return usage } else { return nil }
            }.first)
            return (text(parts), usage)
        }
        var messages = [ModelMessage(role: .user, content: "Once upon a time")]
        let first = try await turn(messages)
        #expect(first.usage.decoded == first.usage.input, "nothing is kept before the first turn")
        messages += [ModelMessage(role: .assistant, content: first.text), ModelMessage(role: .user, content: "The little girl")]
        let warm = try await turn(messages)
        let decoded = try #require(warm.usage.decoded)
        #expect(decoded < warm.usage.input, "the first turn is still in the context")
        await engine.unload()
        let cold = try await turn(messages)
        #expect(cold.usage.decoded == cold.usage.input, "the unload freed the context with the weights")
        #expect(cold.text == warm.text)
    }

    @Test(.timeLimit(.minutes(2)))
    func greedyDecodingGivesTheSameAnswerTwice() async throws {
        let engine = try makeEngine(installFixture: true)
        var params = GenerationParams()
        params.temperature = 0
        params.maxTokens = 16
        let first = text(try await collect(engine, prompt: "The little girl", params: params))
        let second = text(try await collect(engine, prompt: "The little girl", params: params))
        #expect(first == second)
    }

    @Test(.timeLimit(.minutes(2)))
    func droppingTheStreamStopsGenerationAndFreesTheEngineForTheNextChat() async throws {
        let engine = try makeEngine(installFixture: true)
        var long = GenerationParams()
        long.temperature = 0.8
        long.maxTokens = 400
        let model = entry.descriptor(isInstalled: true)
        let messages = [ModelMessage(role: .user, content: "Tell a long story.")]
        for try await _ in engine.model(for: model).stream(ModelRequest(prompt: ModelPrompt(messages: messages), settings: long)) {
            break // consumer walks away after the first delta
        }
        var short = GenerationParams()
        short.temperature = 0
        short.maxTokens = 4
        let deltas = try await collect(engine, prompt: "Hi", params: short)
        guard case .finish? = deltas.last else {
            Issue.record("the second chat must complete after the first was dropped")
            return
        }
    }
}

/// The tool text is the model's own (agent v2 K2b): the engine lists `.tools` for the families that have a format, only when
/// the switch is on, and its models ask the `Agent` for the local tool rounds.
struct GGUFEngineToolTextTests {
    private func makeEngine(toolsOn: Bool?) throws -> GGUFEngine {
        let storage = LocalModelStorage(root: makeTempDirectory())
        try installPlaceholder(sampleGGUF(repo: "org/Qwen3-GGUF", file: "q.gguf"), path: "q.gguf", in: storage)
        try installPlaceholder(sampleGGUF(repo: "org/Phi-4-GGUF", file: "p.gguf"), path: "p.gguf", in: storage)
        let catalog = CatalogService(
            bundled: { CatalogDocument(schemaVersion: 1, updatedAt: nil, models: []) },
            cacheDirectory: makeTempDirectory(), settings: { CatalogSettings() })
        guard let toolsOn else { return GGUFEngine(storage: storage, catalog: catalog) }
        return GGUFEngine(storage: storage, catalog: catalog, isToolsEnabled: { toolsOn })
    }

    @Test func onlyFamiliesWithAFormatGetTheToolsCapabilityAndOnlyWhenSwitchedOn() async throws {
        let on = try await makeEngine(toolsOn: true).availableModels()
        #expect(on.count == 2)
        #expect(on.allSatisfy { $0.capabilities.contains(.tools) == (LocalToolFormat.detect(for: $0) != nil) })
        #expect(on.contains { $0.capabilities.contains(.tools) } && on.contains { !$0.capabilities.contains(.tools) })
        for engine in [try makeEngine(toolsOn: false), try makeEngine(toolsOn: nil)] {
            #expect(try await engine.availableModels().allSatisfy { !$0.capabilities.contains(.tools) }, "off by default")
        }
    }

    @Test func aModelAsksForTheLocalToolRounds() async throws {
        let engine = try makeEngine(toolsOn: true)
        let model = try #require(try await engine.availableModels().first)
        let traits = engine.model(for: model).traits
        #expect(traits.maxToolRounds == LocalToolText.maxRounds - 1)
        #expect(traits.budget != nil && !traits.runsTools)
    }
}
