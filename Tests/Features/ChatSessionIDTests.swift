import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// Keeps the session id of every request an engine got, and whether it was the title's.
private final class SessionLog: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [(id: UUID?, isTitle: Bool)] = []
    var replies: [UUID?] { lock.withLock { raw.filter { !$0.isTitle }.map { $0.id } } }
    var titles: [UUID?] { lock.withLock { raw.filter { $0.isTitle }.map { $0.id } } }
    func add(_ id: UUID?, isTitle: Bool) { lock.withLock { raw.append((id, isTitle)) } }
}

private struct SessionEngine: ModelProvider {
    let source: ModelSource = .apple
    let models: [ModelDescriptor]
    let log: SessionLog

    func availableModels() async throws -> [ModelDescriptor] { models }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            let isTitle = request.prompt.system == TitleLogic.systemPrompt
            log.add(request.sessionID, isTitle: isTitle)
            return AsyncThrowingStream { continuation in
                continuation.yield(.text(isTitle ? "Trip to Lisbon" : "Reply."))
                continuation.yield(.finish(reason: "stop"))
                continuation.finish()
            }
        }
    }
}

/// Agent v2 U14: a chat's replies carry its thread id, so a local model can keep its context between turns. Requests
/// that are not a turn of the chat carry none, and always start fresh.
@MainActor
struct ChatSessionIDTests {
    private func chat(_ log: SessionLog) async throws -> ChatViewModel {
        let registry = ModelRegistry()
        registry.register(SessionEngine(models: [testModel()], log: log))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let vm = ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
        vm.generatesTitles = true
        return vm
    }

    private func say(_ vm: ChatViewModel, _ text: String) async {
        vm.input = text
        await vm.send()?.value
        await vm.titleTask?.value
    }

    @Test func everyReplyOfAChatCarriesItsThreadIDAndTheTitleRequestCarriesNone() async throws {
        let log = SessionLog()
        let vm = try await chat(log)
        await say(vm, "Plan a week in Lisbon")
        await say(vm, "And the second week?")
        let thread = try #require(vm.thread)
        #expect(log.replies == [thread.id, thread.id], "the same id on every turn")
        #expect(log.titles == [nil], "a title is asked once, outside the chat")
    }

    @Test func twoChatsHaveTwoSessionIDs() async throws {
        let log = SessionLog()
        let one = try await chat(log)
        let two = try await chat(log)
        await say(one, "First chat")
        await say(two, "Second chat")
        let ids = log.replies
        #expect(ids.count == 2 && ids[0] != nil && ids[0] != ids[1])
    }
}
