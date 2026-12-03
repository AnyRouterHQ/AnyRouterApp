import Foundation
import Testing
@testable import AnyRouter

/// The one request a page makes to a model: the fixed prompt, one user message, and no photo left behind.
@MainActor
struct PaperModelReaderTests {
    private func make(_ engine: ScriptedEngine) -> (PaperModelReader, AttachmentStore, ModelDescriptor) {
        let registry = ModelRegistry()
        registry.register(engine)
        let store = AttachmentStore(root: FileManager.default.temporaryDirectory.appending(path: "paper-\(UUID().uuidString)"))
        return (PaperModelReader(registry: registry, store: store), store, engine.models[0])
    }

    private func pendingFiles(_ store: AttachmentStore) -> [String] {
        let folder = store.root.appending(path: AttachmentStore.pendingFolder)
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    @Test func thePageIsAskedUnderTheFixedPromptAndTheAnswerIsJoined() async throws {
        let engine = ScriptedEngine(chunks: ["# Ti", "tle"])
        let (reader, store, model) = make(engine)
        let answer = try await reader.read(Data([0xFF, 0xD8, 0xFF]), model: model)
        #expect(answer == "# Title")
        #expect(engine.systemPromptsSeen.seen == [PaperLogic.prompt])
        #expect(engine.messagesSeen.lastTexts == [PaperLogic.request])
        #expect(engine.usedModels.values == [model.id])
        #expect(pendingFiles(store).isEmpty, "the photo is removed once the model has answered")
    }

    @Test func aFailedReadThrowsAndStillRemovesThePhoto() async {
        let (reader, store, model) = make(ScriptedEngine(failure: "offline"))
        await #expect(throws: TestFailure.self) {
            _ = try await reader.read(Data([0xFF, 0xD8, 0xFF]), model: model)
        }
        #expect(pendingFiles(store).isEmpty)
    }
}
