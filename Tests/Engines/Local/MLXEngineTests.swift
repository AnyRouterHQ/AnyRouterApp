import Foundation
import Testing
@testable import AnyRouter

struct MLXConversationTests {
    private func chat(_ role: ModelMessage.Role, _ text: String) -> ModelMessage {
        ModelMessage(role: role, content: text)
    }

    @Test func lastMessageBecomesThePromptAndEarlierTurnsBecomeHistory() throws {
        let result = try MLXConversation.split(
            messages: [chat(.user, "u1"), chat(.assistant, "a1"), chat(.user, "u2")], systemPrompt: nil)
        #expect(result.prompt == "u2")
        #expect(result.history == [PromptMessage(role: "user", content: "u1"), PromptMessage(role: "assistant", content: "a1")])
        #expect(result.instructions == nil)
    }

    @Test func systemMessagesAndTheParamsPromptBecomeInstructions() throws {
        let fromParams = try MLXConversation.split(messages: [chat(.user, "hi")], systemPrompt: "Be brief.")
        #expect(fromParams.instructions == "Be brief.")
        #expect(fromParams.history.isEmpty)

        let fromThread = try MLXConversation.split(
            messages: [chat(.system, "A"), chat(.system, "B"), chat(.user, "hi")], systemPrompt: "ignored")
        #expect(fromThread.instructions == "A\n\nB")
        #expect(fromThread.history.isEmpty, "system messages never count as history")
    }

    @Test func aChatWithNoUserTurnIsRefused() {
        #expect(throws: MLXError.emptyConversation) {
            _ = try MLXConversation.split(messages: [], systemPrompt: "sys")
        }
        #expect(throws: MLXError.emptyConversation) {
            _ = try MLXConversation.split(messages: [ModelMessage(role: .system, content: "only system")], systemPrompt: nil)
        }
    }
}

struct MLXEngineTests {
    private let entry = sampleMLX(repo: "org/model-4bit", title: "Tiny MLX")

    private func makeEngine(installed: Bool) throws -> MLXEngine {
        let storage = LocalModelStorage(root: makeTempDirectory())
        if installed {
            let url = storage.partialFileURL(forEntryID: entry.id, path: "config.json")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: url)
            try ModelInstaller.verifyAndInstall(
                DownloadJobRecord(entry: entry, files: [HFFile(path: "config.json", size: 2)]), storage: storage)
        }
        let catalog = CatalogService(
            bundled: { CatalogDocument(schemaVersion: 1, updatedAt: nil, models: []) },
            cacheDirectory: makeTempDirectory(), settings: { CatalogSettings() })
        return MLXEngine(storage: storage, catalog: catalog)
    }

    private func drain(_ engine: MLXEngine) async throws {
        let model = entry.descriptor(isInstalled: true)
        for try await _ in engine.model(for: model).stream(ModelRequest(prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "hi")]))) {}
    }

    @Test func engineListsOnlyInstalledMLXModels() async throws {
        let engine = try makeEngine(installed: true)
        let models = try await engine.availableModels()
        #expect(models.map(\.id) == [entry.id])
        #expect(models.first?.source == .mlx)
        #expect(engine.source == .mlx)
        #expect(try await makeEngine(installed: false).availableModels().isEmpty)
    }

    #if targetEnvironment(simulator)
    @Test func simulatorReportsMLXUnavailableWithAReasonTheUICanShow() async throws {
        guard case .unavailable(let reason) = MLXEngine.availability else {
            Issue.record("MLX must be unavailable in the Simulator")
            return
        }
        #expect(!reason.isEmpty)
        let engine = try makeEngine(installed: true)
        await #expect(throws: MLXError.unavailable(reason)) { try await drain(engine) }
    }
    #else
    @Test func deviceReportsMLXAvailable() {
        #expect(MLXEngine.availability == .available)
    }

    @Test func streamingAModelThatIsNotDownloadedFailsWithAClearError() async throws {
        let engine = try makeEngine(installed: false)
        await #expect(throws: MLXError.modelNotInstalled(entry.id)) { try await drain(engine) }
    }
    #endif
}

/// The tool text is the model's own (agent v2 K2b), as for GGUF.
struct MLXEngineToolTextTests {
    private func makeEngine(toolsOn: Bool?) throws -> MLXEngine {
        let storage = LocalModelStorage(root: makeTempDirectory())
        try installPlaceholder(sampleMLX(repo: "org/Qwen3-4bit"), path: "config.json", in: storage)
        try installPlaceholder(sampleMLX(repo: "org/Phi-4-4bit"), path: "config.json", in: storage)
        let catalog = CatalogService(
            bundled: { CatalogDocument(schemaVersion: 1, updatedAt: nil, models: []) },
            cacheDirectory: makeTempDirectory(), settings: { CatalogSettings() })
        guard let toolsOn else { return MLXEngine(storage: storage, catalog: catalog) }
        return MLXEngine(storage: storage, catalog: catalog, isToolsEnabled: { toolsOn })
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
