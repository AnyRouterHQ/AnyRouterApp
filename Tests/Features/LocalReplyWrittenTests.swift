import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// Agent v2 K3b4: a local reply is kept as its model generated it, and the next turn on that model sends those bytes, so
/// its kept context reads the turn as an append. The chat shows and saves the answer as before.
@MainActor
struct LocalReplyWrittenTests {
    private let raw = "<think>\nA color.\n</think>\n\nBlue."

    private func chat(_ model: ModelDescriptor) async throws -> ChatViewModel {
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(source: model.source, models: [model], chunks: ["<think>\nA col", "or.\n</think>\n\nBlue."]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        return ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
    }

    @Test func aLocalReplyGoesBackToItsModelAsWrittenAndShowsTheAnswer() async throws {
        let local = testModel(id: "gguf/acme/tiny-GGUF/tiny.gguf", source: .gguf)
        let vm = try await chat(local)
        vm.input = "Name a color."
        await vm.send()?.value
        let thread = try #require(vm.thread)
        let reply = try #require(vm.messages.last)
        #expect(reply.content == "Blue.", "the chat shows the answer without the reasoning")
        #expect(reply.writtenText == raw)

        let sameModel = vm.turns(of: thread, for: local).last
        #expect(sameModel?.content == "Blue." && sameModel?.written == raw)
        let other = testModel(id: "gguf/acme/other-GGUF/other.gguf", source: .gguf)
        #expect(vm.turns(of: thread, for: other).allSatisfy { $0.written == nil }, "another model reads the answer only")
    }

    @Test func aCloudOrAppleReplyKeepsNoWrittenText() async throws {
        let vm = try await chat(testModel())
        vm.input = "Name a color."
        await vm.send()?.value
        #expect(vm.messages.last?.content == "Blue.")
        #expect(vm.messages.last?.writtenText == nil)
    }
}
