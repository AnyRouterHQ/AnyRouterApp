import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct HomeTests {
    private func model(_ id: String, _ source: ModelSource, name: String? = nil, caps: ModelCapabilities = [.chat]) -> ModelDescriptor {
        ModelDescriptor(id: id, source: source, displayName: name ?? id, contextLength: nil,
                        capabilities: caps, sizeBytes: nil, isInstalled: true)
    }

    @Test func subtitleSaysWhereItRunsAndNeverRepeatsTheModelName() {
        #expect(HomeLogic.subtitle(for: nil) == HomeLogic.noModelSubtitle)
        #expect(HomeLogic.subtitle(for: model("anyrouter/anyrouter/auto", .anyrouter, name: "Auto"))
            == "Using AnyRouter · picks the best model")
        #expect(HomeLogic.subtitle(for: model("anyrouter/openai/gpt-x", .anyrouter, name: "GPT X"))
            == "Using AnyRouter")
        #expect(HomeLogic.subtitle(for: model("apple/foundation", .apple)).contains("Apple Intelligence"))
        let local = HomeLogic.subtitle(for: model("mlx/x", .mlx, name: "Qwen3 1.7B"))
        #expect(local == "Runs on this device")
        #expect(!local.contains("Qwen3"))
    }

    @Test func theStartButtonsShowOnlyWhenNoModelCanAnswerAndThatIsKnown() {
        var off = model("apple/foundation", .apple)
        off.isInstalled = false
        #expect(!HomeLogic.needsStart(hasModel: true, hasLoaded: true, models: []))
        #expect(!HomeLogic.needsStart(hasModel: false, hasLoaded: false, models: []), "a launch does not flash them")
        #expect(HomeLogic.needsStart(hasModel: false, hasLoaded: false, models: [off]), "a slow cloud list does not hold them back")
        #expect(HomeLogic.needsStart(hasModel: false, hasLoaded: true, models: []))
    }

    @Test func theDownloadButtonNamesTheModelAndItsSizeWhenKnown() {
        var descriptor = testModel(id: "gguf/org/repo/file.gguf", source: .gguf)
        descriptor.sizeBytes = nil
        var entry = LocalModelEntry(descriptor: descriptor, summary: "", tags: [], fit: .fits, isUserAdded: false)
        #expect(HomeLogic.downloadTitle(entry) == "Download \(descriptor.shortName)")
        entry.descriptor.sizeBytes = 700_000_000
        #expect(HomeLogic.downloadTitle(entry).hasSuffix(")"))
    }

    @Test func theThinkingSwitchShowsOnlyWhereItChangesTheAnswer() {
        let reasons: ModelCapabilities = [.chat, .reasoning]
        for id in [
            "gguf/unsloth/Qwen3-1.7B-GGUF/q4.gguf", "gguf/unsloth/Qwen3.5-4B-GGUF/q4.gguf", "gguf/LiquidAI/LFM3-VL-2B-GGUF/q4.gguf",
            "gguf/openbmb/MiniCPM5-2B-GGUF/q4.gguf", "gguf/ibm-granite/granite-4.2-3b-GGUF/q4.gguf",
            "gguf/ggml-org/SmolLM3-3B-GGUF/q4.gguf", "gguf/Nanbeige/Nanbeige4.3-3B-GGUF/q4.gguf",
        ] {
            #expect(model(id, .gguf, caps: reasons).supportsThinking, "\(id)")
        }
        #expect(!model("gguf/someone/Qwen3-Coder-GGUF/q4.gguf", .gguf).supportsThinking, "the catalog does not say it can think")
        #expect(!model("gguf/anyrouter/Inkling-2-Mini-GGUF/q2.gguf", .gguf, caps: reasons).supportsThinking, "it always thinks")
        #expect(!model("gguf/Mincofficial/Minico-M2-1.7B-GGUF/q4.gguf", .gguf, caps: reasons).supportsThinking, "it always thinks")
        #expect(!model("mlx/mlx-community/Qwen3-1.7B-4bit", .mlx, caps: reasons).supportsThinking, "MLX is not told")
        #expect(!model("apple/foundation", .apple, caps: reasons).supportsThinking)
        #expect(!cloudModel("x/reasons-its-own-way", reasoning: true).supportsThinking, "a reasoning model without the setting")
        #expect(thinkingCloudModel().supportsThinking)
    }

    private func makeVM(engineModel: ModelDescriptor, container: ModelContainer, context: ModelContext? = nil, thread: ThreadRecord? = nil) async -> ChatViewModel {
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(source: engineModel.source, models: [engineModel], chunks: ["ok"]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        return ChatViewModel(thread: thread, context: context ?? ModelContext(container), registry: registry,
                             settings: AppSettings(defaults: testDefaults()), models: models)
    }

    @Test func viewModelExposesThinkingSupportPerSelectedModel() async throws {
        let container = try ModelContainer.anyRouter(inMemory: true)
        let reasoning = await makeVM(engineModel: thinkingCloudModel(), container: container)
        let plain = await makeVM(engineModel: model("apple/p", .apple), container: container)
        #expect(reasoning.supportsThinking)
        #expect(!plain.supportsThinking)
    }

    @Test func thinkingFlagPersistsWithTheThread() async throws {
        let container = try ModelContainer.anyRouter(inMemory: true)
        let r = thinkingCloudModel()
        let context = ModelContext(container)
        let vm = await makeVM(engineModel: r, container: container, context: context)
        vm.setThinkingEnabled(true)
        vm.input = "hello"
        await vm.send()?.value
        let thread = try #require(vm.thread)
        #expect(thread.thinkingEnabled)

        let again = await makeVM(engineModel: r, container: container, context: context, thread: thread)
        #expect(again.thinkingEnabled)
        again.setThinkingEnabled(false)
        let reload = ModelContext(container)
        let id = thread.id
        let stored = try reload.fetch(FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == id })).first
        #expect(stored?.thinkingEnabled == false)
    }
}
