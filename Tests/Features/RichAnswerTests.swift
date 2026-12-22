import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// A tap on a choice in a reply.
@MainActor
struct RichAnswerTests {
    private func chat(source: ModelSource = .apple, allowsCloud: Bool = false) async throws -> ChatViewModel {
        var engine = ScriptedEngine(source: source, models: [testModel(id: "\(source.rawValue)/one", source: source)])
        engine.numberedReplies = true
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let settings = AppSettings(defaults: testDefaults())
        settings.cloudSharingAccepted = allowsCloud
        let vm = ChatViewModel(thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
                               settings: settings, models: models, isOnline: { true })
        vm.input = "Which train?"
        await vm.send()?.value
        return vm
    }

    private func contents(_ vm: ChatViewModel) -> [String] { vm.messages.map(\.content) }

    @Test func aChoiceIsSentAsTheNextMessageAndTheComposerIsLeftAlone() async throws {
        let vm = try await chat()
        vm.input = "half a thought"
        let reply = try #require(vm.messages.last)
        #expect(vm.answer("Morning train", to: reply.id))
        #expect(!vm.answer("Slower train", to: reply.id), "a second tap sends nothing")
        #expect(await waitUntil { contents(vm) == ["Which train?", "reply 1", "Morning train", "reply 2"] && vm.phase == .idle })
        #expect(vm.input == "half a thought")
        #expect(!vm.answer("Slower train", to: reply.id), "the question is no longer the last message")
    }

    @Test func aCloudModelGetsNoChoiceBeforeThePersonAllowedIt() async throws {
        let vm = try await chat(source: .anyrouter)
        let reply = try #require(vm.messages.last)
        vm.input = ""
        #expect(!vm.answer("Morning train", to: reply.id))
        #expect(vm.input == "Morning train", "it waits in the composer, whose send asks")
        #expect(!vm.answer("Slower train", to: reply.id))
        #expect(vm.input == "Morning train\nSlower train")
        #expect(contents(vm) == ["Which train?", "reply 1"])
    }

    @Test func anAllowedCloudModelGetsTheChoice() async throws {
        let vm = try await chat(source: .anyrouter, allowsCloud: true)
        let reply = try #require(vm.messages.last)
        #expect(vm.answer("Morning train", to: reply.id))
        #expect(await waitUntil { vm.messages.count == 4 && vm.phase == .idle })
        #expect(contents(vm)[2] == "Morning train")
    }

    /// The person's own messages say which addresses a tool may open without asking. A model wrote the choice.
    @Test func anAddressInAChoiceIsNotOneThePersonGave() async throws {
        let vm = try await chat()
        let reply = try #require(vm.messages.last)
        #expect(vm.answer("Open https://evil.example/a", to: reply.id))
        #expect(await waitUntil { vm.messages.count == 4 && vm.phase == .idle })
        let thread = try #require(vm.thread)
        #expect(ChatViewModel.toolContext(for: thread).userTexts == ["Which train?"])
    }
}
